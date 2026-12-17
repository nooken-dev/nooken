//! Point-and-walk navigation for the existing circular body. Direct lines are
//! cheap enough to resolve during the click. Detours search a private snapshot
//! on one cancellable worker. The host still sweeps every actual step in walk().
use super::{Layout, Obb, outdoors};
use glam::Vec2;
use std::{
    cmp::Reverse,
    collections::BinaryHeap,
    sync::{
        Arc,
        atomic::{AtomicU64, Ordering},
        mpsc::{self, Receiver, Sender, TryRecvError},
    },
    thread::{self, JoinHandle},
};

#[derive(Default)]
pub(super) struct Planner {
    serial: Arc<AtomicU64>,
    worker: Option<JoinHandle<()>>,
    requests: Option<Sender<Query>>,
    result: Option<Receiver<Vec<Vec2>>>,
    ready: Option<Vec<Vec2>>,
}

struct Query {
    ticket: u64,
    map: Map,
    reply: Sender<Vec<Vec2>>,
}

impl Planner {
    fn submit(&mut self, map: Map) {
        let serial = self.serial.clone();
        if self.requests.is_none() {
            let (tx, rx) = mpsc::channel::<Query>();
            let start = thread::Builder::new()
                .name("island-path".into())
                .spawn(move || {
                    while let Ok(query) = rx.recv() {
                        let cancelled = || serial.load(Ordering::Relaxed) != query.ticket;
                        if !cancelled() {
                            let route = query.map.route(&cancelled);
                            let _ = query.reply.send(route);
                        }
                    }
                });
            let Ok(worker) = start else {
                self.ready = Some(vec![]);
                return;
            };
            self.worker = Some(worker);
            self.requests = Some(tx);
        }
        let (reply, result) = mpsc::channel();
        self.result = Some(result);
        let query = Query {
            ticket: self.serial.load(Ordering::Relaxed),
            map,
            reply,
        };
        if self
            .requests
            .as_ref()
            .is_none_or(|tx| tx.send(query).is_err())
        {
            self.ready = Some(vec![]);
            self.result = None;
        }
    }

    fn cancel(&mut self) {
        self.serial.fetch_add(1, Ordering::Relaxed);
        self.ready = None;
        self.result = None;
    }
}

impl Drop for Planner {
    fn drop(&mut self) {
        self.cancel();
        self.requests.take();
        if let Some(worker) = self.worker.take() {
            // The GDExtension must never unload beneath a running query.
            let _ = worker.join();
        }
    }
}

impl Layout {
    /// The outline is already inset for the body at the pier. Interiors use
    /// the same inset box as walk() and ignore outdoor terrain altogether.
    pub fn request_path(
        &mut self,
        area: &str,
        from: Vec2,
        to: Vec2,
        radius: f32,
        coast: Vec<Vec2>,
    ) {
        self.planner
            .request(self.path_map(area, from, to, radius, coast));
    }

    pub fn request_worker_path(
        &mut self,
        area: &str,
        from: Vec2,
        to: Vec2,
        radius: f32,
        coast: Vec<Vec2>,
    ) {
        self.courier
            .request(self.path_map(area, from, to, radius, coast));
    }

    /// Resolve the same physical target for planning and for the final reach
    /// check. Visitors, the interior exit and floor drops supply a live point.
    fn interaction(&self, area: &str, id: &str, point: Vec2) -> Option<Reach> {
        if id.starts_with('@') {
            // A tabletop drop must reach the chosen spot, even when Kitt
            // can already touch a different edge of the same table.
            let support = if let Some(key) = id.strip_prefix("@drop:") {
                let base = self.data.objects.get(key)?;
                if base.area != area || !base.stand() || !base.spec().surface {
                    return None;
                }
                Some(base.bounds(false))
            } else {
                None
            };
            return point.is_finite().then_some(Reach {
                shape: Obb {
                    center: point,
                    half: Vec2::ZERO,
                    axes: glam::Mat2::IDENTITY,
                },
                range: if support.is_some() {
                    1.28
                } else if matches!(id, "@exit" | "@drop") {
                    0.94
                } else {
                    1.34
                },
                support,
            });
        }
        let item = self.data.objects.get(id)?;
        if !item.holder.is_empty() {
            return None;
        }
        let mut shape = item.bounds(false);
        let mut support = None;
        let mut range = 0.9;
        if !item.on.is_empty() {
            let base = self.data.objects.get(&item.on)?;
            if base.area != area || !base.stand() {
                return None;
            }
            let pose = base.bounds(true);
            shape.center = pose.center + pose.axes * shape.center;
            shape.axes = pose.axes * shape.axes;
            // Reach over the supporting tabletop, never through a wall.
            if base.spec().surface && !item.spec().wall {
                support = Some(base.bounds(false));
                range = 1.28;
            }
        } else if item.area != area {
            return None;
        } else if item.spec().room {
            // Only the front door is an entrance, even on a rotated house.
            shape.center += shape.axes.y_axis * shape.half.y;
            shape.half = Vec2::new(0.32, 0.);
        }
        Some(Reach {
            shape,
            range,
            support,
        })
    }

    pub fn in_reach(&self, area: &str, from: Vec2, id: &str, point: Vec2) -> bool {
        let blocks = self.blocks.get(area).map_or(&[][..], Vec::as_slice);
        self.interaction(area, id, point)
            .is_some_and(|reach| reach.allows(from, blocks, 0.))
    }

    pub fn request_approach(
        &mut self,
        area: &str,
        from: Vec2,
        id: &str,
        point: Vec2,
        radius: f32,
        coast: Vec<Vec2>,
    ) {
        let map = self.interaction(area, id, point).and_then(|reach| {
            // The centre of a solid target isn't a walkable path endpoint.
            let mut map = self.path_map(area, from, from, radius, coast)?;
            let edge = reach.nearest(from);
            map.to = edge + (from - edge).clamp_length_max(reach.range - MARGIN);
            map.reach = Some(reach);
            Some(map)
        });
        self.planner.request(map);
    }

    fn path_map(
        &self,
        area: &str,
        from: Vec2,
        to: Vec2,
        radius: f32,
        coast: Vec<Vec2>,
    ) -> Option<Map> {
        let limits = self.data.dimensions(area)?;
        if !self.can_stand(area, from, radius) || !self.can_stand(area, to, radius) {
            return None;
        }
        let radius = radius.clamp(0.12, 0.7);
        let (outline, extent) = if outdoors(area) {
            if !(3..=4096).contains(&coast.len())
                || coast
                    .iter()
                    .any(|v| !v.is_finite() || v.abs().max_element() > 44.)
            {
                return None;
            }
            let extent = coast.iter().fold(Vec2::ZERO, |acc, p| acc.max(p.abs()));
            (coast, extent)
        } else {
            (vec![], limits - Vec2::splat(radius))
        };
        let map = Map {
            from,
            to,
            reach: None,
            radius,
            extent,
            outline,
            blocks: self.blocks.get(area).cloned().unwrap_or_default(),
        };
        (map.contains(from) && map.contains(to)).then_some(map)
    }

    /// None means the current request is still running. An empty vector is
    /// a finished search with no safe route. No previous result is reused.
    pub fn poll_path(&mut self) -> Option<Vec<Vec2>> {
        self.planner.poll()
    }

    pub fn poll_worker_path(&mut self) -> Option<Vec<Vec2>> {
        self.courier.poll()
    }

    pub fn cancel_path(&mut self) {
        self.planner.cancel();
    }
}

impl Planner {
    fn request(&mut self, map: Option<Map>) {
        self.cancel();
        let Some(map) = map else {
            self.ready = Some(vec![]);
            return;
        };
        let valid = map
            .reach
            .is_none_or(|r| map.contains(map.to) && r.allows(map.to, &map.blocks, 0.));
        if valid && map.clear(map.from, map.to, 0.) {
            self.ready = Some(vec![map.to]);
        } else {
            self.submit(map);
        }
    }

    fn poll(&mut self) -> Option<Vec<Vec2>> {
        if self.ready.is_some() {
            return self.ready.take();
        }
        let result = match self.result.as_ref()?.try_recv() {
            Ok(path) => path,
            Err(TryRecvError::Empty) => return None,
            Err(TryRecvError::Disconnected) => vec![],
        };
        self.result = None;
        Some(result)
    }
}

struct Map {
    from: Vec2,
    to: Vec2,
    reach: Option<Reach>,
    radius: f32,
    extent: Vec2,
    outline: Vec<Vec2>,
    blocks: Vec<Obb>,
}

// Leave room for steering tolerance without allowing an action at a distance.
const MARGIN: f32 = 0.06;

#[derive(Clone, Copy)]
struct Reach {
    shape: Obb,
    range: f32,
    support: Option<Obb>,
}

impl Reach {
    fn nearest(self, p: Vec2) -> Vec2 {
        let b = self.shape;
        let local = b.axes.transpose() * (p - b.center);
        b.center + b.axes * local.clamp(-b.half, b.half)
    }

    fn allows(self, p: Vec2, blocks: &[Obb], margin: f32) -> bool {
        let delta = self.nearest(p) - p;
        let distance = delta.length();
        if distance > self.range - margin {
            return false;
        }
        if distance < 0.025 {
            return true;
        }
        // Stop just shy of the object's own surface. Even a thin fence
        // or a closed door between the hands and the object blocks use.
        let segment = delta * (1. - 0.02 / distance);
        let inv = segment.length_squared().recip();
        !blocks.iter().any(|b| {
            !self
                .support
                .is_some_and(|s| s.center == b.center && s.half == b.half && s.axes == b.axes)
                && obstacle(b, p, segment, inv, 0.008, 0.)
        })
    }
}

fn edges(polygon: &[Vec2]) -> impl Iterator<Item = (Vec2, Vec2)> + '_ {
    polygon
        .iter()
        .copied()
        .zip(polygon.iter().copied().cycle().skip(1))
}

fn crossing(a: Vec2, b: Vec2, y: f32) -> Option<f32> {
    ((a.y > y) != (b.y > y)).then(|| (b.x - a.x) * ((y - a.y) / (b.y - a.y)) + a.x)
}

fn distance_squared(p: Vec2, half: Vec2) -> f32 {
    (p.abs() - half).max(Vec2::ZERO).length_squared()
}

// Exact segment vs. a rectangle swept by a circle. The first tests reject
// disjoint projections and detect contact with the two endpoints. For an
// interior closest point the segment either crosses the box or touches one
// of the four rounded corners, including the parallel-edge case.
fn obstacle(b: &Obb, a: Vec2, v: Vec2, inv_length2: f32, radius: f32, padding: f32) -> bool {
    let local = b.axes.transpose();
    let start = local * (a - b.center);
    let delta = local * v;
    let center = start + delta * 0.5;
    let span = delta.abs() * 0.5 + b.half;
    let gap = (center.abs() - span).max_element();
    if gap >= radius + padding {
        return false;
    }
    let end_distance = distance_squared(start, b.half).min(distance_squared(start + delta, b.half));
    // Match can_stand's contact tolerance, including a walker leaving a wall.
    let min_r = radius - 0.0005;
    if end_distance < min_r * min_r {
        return true;
    }
    let r = if padding > 0. {
        (radius + padding)
            .min(end_distance.sqrt() - 0.0001)
            .max(min_r)
    } else {
        min_r
    };
    if gap >= r {
        return false;
    }
    if gap <= 0. && center.perp_dot(delta).abs() <= b.half.dot(delta.perp().abs()) {
        return true;
    }
    let half = b.half;
    let flip = Vec2::new(half.x, -half.y);
    for corner in [half, -half, flip, -flip] {
        let p = corner - start;
        let t = (p.dot(delta) * inv_length2).clamp(0., 1.);
        if (p - delta * t).length_squared() < r * r {
            return true;
        }
    }
    false
}

impl Map {
    fn contains(&self, p: Vec2) -> bool {
        if self.outline.is_empty() {
            return p.abs().cmple(self.extent + Vec2::splat(0.00051)).all();
        }
        edges(&self.outline)
            .filter_map(|(a, b)| crossing(a, b, p.y))
            .filter(|x| *x > p.x)
            .count()
            % 2
            == 1
    }

    fn clear(&self, a: Vec2, b: Vec2, padding: f32) -> bool {
        let v = b - a;
        if v.length_squared() < 1e-12 {
            return true;
        }
        let inv_len2 = 1. / v.length_squared();
        if self
            .blocks
            .iter()
            .any(|shape| obstacle(shape, a, v, inv_len2, self.radius, padding))
        {
            return false;
        }
        // Both endpoints are inside the polygon. Crossing the outline would
        // step into the surf or cut across a rope post.
        for (p, q) in edges(&self.outline) {
            let edge = q - p;
            let cross = v.perp_dot(edge);
            if cross.abs() < 1e-9 {
                continue;
            }
            let w = p - a;
            let t = w.perp_dot(edge) / cross;
            if !(0.000001..0.999999).contains(&t) {
                continue;
            }
            let u = w.perp_dot(v) / cross;
            if (0.0..=1.0).contains(&u) {
                return false;
            }
        }
        true
    }

    fn route(&self, cancelled: &impl Fn() -> bool) -> Vec<Vec2> {
        // The fine pass handles narrow angled passages between furnishings.
        for spacing in [1. / 6., 1. / 12.] {
            if cancelled() {
                break;
            }
            if let Some(steps) =
                Grid::build(self, spacing, cancelled).and_then(|grid| grid.find(self, cancelled))
                && let Some(route) = self.smooth(&steps, cancelled)
            {
                return route;
            }
        }
        vec![]
    }

    fn smooth(&self, raw: &[Vec2], cancelled: &impl Fn() -> bool) -> Option<Vec<Vec2>> {
        let mut route = Vec::new();
        let mut i = 0;
        while i + 1 < raw.len() {
            if cancelled() {
                return None;
            }
            let mut near = i;
            let mut far = raw.len() - 1;
            // Prefer slightly rounded clearance at bends. Adjacent grid
            // points remain usable even in a passage with no extra space.
            if self.clear(raw[i], raw[far], 0.055) {
                near = far;
            } else {
                while near + 1 < far {
                    let mid = (near + far) / 2;
                    if self.clear(raw[i], raw[mid], 0.055) {
                        near = mid;
                    } else {
                        far = mid;
                    }
                }
                if near == i {
                    if !self.clear(raw[i], raw[i + 1], 0.) {
                        return None;
                    }
                    near = i + 1;
                }
            }
            route.push(raw[near]);
            i = near;
        }
        Some(route)
    }
}

const BLOCKED: u8 = u8::MAX;
struct Grid {
    pitch: f32,
    cols: usize,
    min: Vec2,
    cost: Vec<u8>,
}

impl Grid {
    fn build(map: &Map, pitch: f32, cancelled: &impl Fn() -> bool) -> Option<Self> {
        // One blocked cell around the edge makes all eight neighbours valid
        // array indices. Grid axes stay aligned with the island's half-metres.
        let extent = (map.extent / pitch).ceil() + Vec2::ONE;
        let cols = 2 * extent.x as usize + 1;
        let rows = 2 * extent.y as usize + 1;
        let min = -extent * pitch;
        let mut cost = vec![BLOCKED; cols * rows];
        if map.outline.is_empty() {
            let lo = ((-map.extent - min) / pitch).ceil().as_uvec2();
            let hi = ((map.extent - min) / pitch).floor().as_uvec2();
            for y in lo.y..=hi.y {
                let row = y as usize * cols;
                cost[row + lo.x as usize..=row + hi.x as usize].fill(0);
            }
        } else {
            // Scan only rows crossed by each shore segment. No second
            // analytic approximation of the curved beach or jetty.
            let mut scans = vec![Vec::new(); rows];
            for (a, b) in edges(&map.outline) {
                let low = ((a.y.min(b.y) - min.y) / pitch).floor() as usize;
                let high = ((a.y.max(b.y) - min.y) / pitch).ceil() as usize;
                for (y, scan) in scans.iter_mut().enumerate().take(high + 1).skip(low) {
                    if let Some(x) = crossing(a, b, min.y + y as f32 * pitch) {
                        scan.push(x);
                    }
                }
            }
            for (y, scan) in scans.iter_mut().enumerate().take(rows - 1).skip(1) {
                scan.sort_unstable_by(f32::total_cmp);
                for segment in scan.as_chunks::<2>().0 {
                    let lo = (((segment[0] - min.x) / pitch).floor() as usize + 1).max(1);
                    let hi = (((segment[1] - min.x) / pitch).ceil() as usize).min(cols - 1);
                    if hi > lo {
                        cost[cols * y + lo..cols * y + hi].fill(0);
                    }
                }
            }
        }
        // Inset by the sagitta of one diagonal step. A segment between
        // neighbouring cells cannot cut a rounded corner through the body.
        let hard2 = map.radius * map.radius + pitch * pitch * 0.5;
        let soft = map.radius + 0.235;
        for b in &map.blocks {
            if cancelled() {
                return None;
            }
            let radius = b.span() + Vec2::splat(soft);
            let lo = ((b.center - radius - min) / pitch).ceil().as_uvec2();
            let hi = ((b.center + radius - min) / pitch).floor().as_uvec2();
            let axes = b.axes.transpose();
            for y in lo.y as usize..=(hi.y as usize).min(rows - 2) {
                let vertical = min.y + y as f32 * pitch - b.center.y;
                for x in lo.x as usize..=(hi.x as usize).min(cols - 2) {
                    let index = cols * y + x;
                    if cost[index] == BLOCKED {
                        continue;
                    }
                    let d2 = distance_squared(
                        axes * Vec2::new(min.x + x as f32 * pitch - b.center.x, vertical),
                        b.half,
                    );
                    if d2 < hard2 {
                        cost[index] = BLOCKED;
                    } else if d2 < soft * soft {
                        let extra = ((soft - d2.sqrt()) * 54.) as u8;
                        cost[index] = cost[index].max(extra);
                    }
                }
            }
        }
        Some(Grid {
            pitch,
            cols,
            min,
            cost,
        })
    }

    fn position(&self, i: usize) -> Vec2 {
        self.min + Vec2::new((i % self.cols) as f32, (i / self.cols) as f32) * self.pitch
    }

    fn closest(&self, p: Vec2, map: &Map) -> Option<usize> {
        let center = ((p - self.min) / self.pitch).round().as_ivec2();
        let rows = self.cost.len() / self.cols;
        for radius in 0i32..=5 {
            let mut best = f32::INFINITY;
            let mut slot = None;
            for dy in -radius..=radius {
                for dx in -radius..=radius {
                    if dx.abs().max(dy.abs()) != radius {
                        continue;
                    }
                    let x = (center.x + dx) as usize;
                    let y = (center.y + dy) as usize;
                    if x >= self.cols || y >= rows {
                        continue;
                    }
                    let index = y * self.cols + x;
                    if self.cost[index] == BLOCKED {
                        continue;
                    }
                    let pt = self.position(index);
                    let distance = p.distance_squared(pt);
                    if distance < best && map.clear(p, pt, 0.) {
                        best = distance;
                        slot = Some(index);
                    }
                }
            }
            if slot.is_some() {
                return slot;
            }
        }
        None
    }

    fn distance(&self, a: usize, b: usize) -> u32 {
        let x = (a % self.cols).abs_diff(b % self.cols);
        let y = (a / self.cols).abs_diff(b / self.cols);
        (10 * x.max(y) + 4 * x.min(y)) as u32
    }

    // When clicking into a fenced yard, the small component is often
    // on the far side. Probe it once before exploring the whole island.
    // Four-way connectivity is sufficient because the A* below permits
    // diagonals only where both orthogonal cells are free.
    fn enclosed(&self, start: usize, end: usize) -> bool {
        let mut seen = vec![false; self.cost.len()];
        let mut queue = vec![end];
        seen[end] = true;
        for index in 0..8192 {
            let Some(&i) = queue.get(index) else {
                return true;
            };
            if i == start {
                return false;
            }
            for j in [i - 1, i + 1, i - self.cols, i + self.cols] {
                if !seen[j] && self.cost[j] != BLOCKED {
                    seen[j] = true;
                    queue.push(j);
                }
            }
        }
        false
    }

    fn find(&self, map: &Map, cancelled: &impl Fn() -> bool) -> Option<Vec<Vec2>> {
        let start = self.closest(map.from, map)?;
        // Search for any clear standing spot in one A* pass. Distance to
        // the reachable region is a lower bound even on diagonal steps.
        let end = if map.reach.is_some() {
            None
        } else {
            Some(self.closest(map.to, map)?)
        };
        let estimate_cost = |i| match map.reach {
            Some(reach) => {
                let p = self.position(i);
                let remaining = p.distance(reach.nearest(p)) - (reach.range - MARGIN);
                (remaining.max(0.) * (14. / std::f32::consts::SQRT_2) / self.pitch) as u32
            }
            None => self.distance(i, end.unwrap()),
        };
        let mut g = vec![u32::MAX; self.cost.len()];
        let mut parent = vec![usize::MAX; self.cost.len()];
        let mut open = BinaryHeap::new();
        let h = estimate_cost(start);
        g[start] = 0;
        open.push(Reverse((h, h, start)));
        let stride = self.cols;
        let mut expanded = 0;
        while let Some(Reverse((score, estimate, i))) = open.pop() {
            if cancelled() {
                return None;
            }
            if g[i] != score - estimate {
                continue;
            }
            expanded += 1;
            if expanded == 1024 && end.is_some_and(|end| self.enclosed(start, end)) {
                return None;
            }
            if end == Some(i)
                || (estimate == 0
                    && map
                        .reach
                        .is_some_and(|r| r.allows(self.position(i), &map.blocks, MARGIN)))
            {
                let mut raw = Vec::new();
                if end.is_some() {
                    raw.push(map.to);
                }
                raw.push(self.position(i));
                let mut k = i;
                while k != start {
                    k = parent[k];
                    raw.push(self.position(k));
                }
                raw.push(map.from);
                raw.reverse();
                return Some(raw);
            }
            for (next, a, b) in [
                (i - 1, i, i),
                (i + 1, i, i),
                (i - stride, i, i),
                (i + stride, i, i),
                (i - stride - 1, i - stride, i - 1),
                (i - stride + 1, i - stride, i + 1),
                (i + stride - 1, i + stride, i - 1),
                (i + stride + 1, i + stride, i + 1),
            ] {
                if self.cost[next] == BLOCKED || self.cost[a] == BLOCKED || self.cost[b] == BLOCKED
                {
                    continue;
                }
                let step = if a == i { 10 } else { 14 };
                let cost = g[i] + step + u32::from(self.cost[next]);
                if cost < g[next] {
                    parent[next] = i;
                    g[next] = cost;
                    let h = estimate_cost(next);
                    open.push(Reverse((cost + h, h, next)));
                }
            }
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use glam::Mat2;
    use std::time::{Duration, Instant};

    const R: f32 = 0.366;

    fn block(x: f32, z: f32, w: f32, d: f32) -> Obb {
        Obb {
            center: Vec2::new(x, z),
            half: Vec2::new(w, d) * 0.5,
            axes: Mat2::IDENTITY,
        }
    }

    fn land() -> Vec<Vec2> {
        [(-7., -7.), (7., -7.), (7., 7.), (-7., 7.)]
            .map(Vec2::from)
            .into()
    }

    fn wait(layout: &mut Layout) -> Vec<Vec2> {
        let start = Instant::now();
        loop {
            if let Some(route) = layout.poll_path() {
                return route;
            }
            assert!(start.elapsed() < Duration::from_secs(5));
            thread::yield_now();
        }
    }

    fn sweep(layout: &Layout, mut position: Vec2, trail: &[Vec2], target: Vec2) {
        assert_eq!(trail.last(), Some(&target));
        for &point in trail {
            let end = layout.walk("bay", position, point - position, R);
            assert!(
                end.distance(point) < 0.002,
                "Contact from {position:?} to {point:?} stopped at {end:?}"
            );
            assert!(layout.can_stand("bay", end, R));
            position = end;
        }
    }

    #[test]
    fn courier_queries_cannot_replace_the_players_route() {
        let mut land_map = Layout::default();
        land_map
            .blocks
            .insert("bay".into(), vec![block(0., 0., 0.2, 3.)]);
        let left = Vec2::new(-3., 0.);
        let right = Vec2::new(3., 0.);
        land_map.request_path("bay", left, right, R, land());
        land_map.request_worker_path("bay", right, left, R, land());
        let player = wait(&mut land_map);
        sweep(&land_map, left, &player, right);
        let start = Instant::now();
        loop {
            if let Some(path) = land_map.poll_worker_path() {
                sweep(&land_map, right, &path, left);
                break;
            }
            assert!(start.elapsed() < Duration::from_secs(5));
            thread::yield_now();
        }
        land_map.request_path("bay", left, right, R, land());
        land_map.request_worker_path("bay", right, left, R, land());
        land_map.request_worker_path("bay", left, Vec2::new(0., 1.), R, land());
        assert_eq!(land_map.poll_worker_path(), Some(vec![]));
        let path = wait(&mut land_map);
        sweep(&land_map, left, &path, right);
    }

    #[test]
    fn straight_queries_finish_without_a_worker_and_honor_coast() {
        let mut l = Layout::default();
        let from = Vec2::new(-3., 2.);
        let to = Vec2::new(3., 2.);
        l.request_path("bay", from, to, R, land());
        assert_eq!(l.poll_path(), Some(vec![to]));
        assert!(l.planner.worker.is_none());
        for bad in [Vec2::new(9., 0.), Vec2::NAN] {
            l.request_path("bay", from, bad, R, land());
            assert_eq!(l.poll_path(), Some(vec![]));
        }
        l.request_path("missing", from, to, R, land());
        assert_eq!(l.poll_path(), Some(vec![]));
        l.request_path("bay", from, to, R, vec![]);
        assert_eq!(l.poll_path(), Some(vec![]));
    }

    #[test]
    fn route_respects_rotated_collision_bounds_and_tangent_starts() {
        let mut l = Layout::default();
        for i in 0..17 {
            let axes = Mat2::from_angle(std::f32::consts::TAU * i as f32 / 17.);
            let mut panel = block(0., 0., 4., 0.16);
            panel.axes = axes;
            l.blocks.insert("bay".into(), vec![panel]);
            let from = axes * Vec2::new(-0.75, -0.08 - R);
            let to = axes * Vec2::new(1.1, 1.4);
            l.request_path("bay", from, to, R, land());
            let trail = wait(&mut l);
            assert!(trail.len() > 1 && trail.len() <= 10, "{trail:?}");
            sweep(&l, from, &trail, to);
        }
    }

    #[test]
    fn approach_searches_alternate_sides_and_cannot_reach_through_fences() {
        let mut l = Layout::default();
        let stone: super::super::Item =
            serde_json::from_str(r#"{"kind":"rock","id":"stone","area":"bay","x":0,"z":0}"#)
                .unwrap();
        let shape = stone.bounds(false);
        l.data.objects.insert(stone.id.clone(), stone);
        let from = Vec2::new(0., 1.22);
        let fence = block(0., 0.71, 3., 0.16);
        l.blocks.insert("bay".into(), vec![shape, fence]);
        // Straight-line distance to the rock is less than an arm's length.
        assert!(!l.in_reach("bay", from, "stone", Vec2::ZERO));
        l.request_approach("bay", from, "stone", Vec2::ZERO, R, land());
        let trail = wait(&mut l);
        let end = *trail.last().unwrap();
        assert!(end.x.abs() > shape.half.x);
        assert!(l.in_reach("bay", end, "stone", Vec2::ZERO));
        sweep(&l, from, &trail, end);

        l.blocks.get_mut("bay").unwrap().extend([
            block(0., -1.5, 3., 0.16),
            block(-1.5, -0.4, 0.16, 2.3),
            block(1.5, -0.4, 0.16, 2.3),
        ]);
        l.request_approach("bay", from, "stone", Vec2::ZERO, R, land());
        assert!(wait(&mut l).is_empty());
    }

    #[test]
    fn direct_approach_stops_at_the_near_edge_and_tracks_a_rotated_entrance() {
        let mut l = Layout::default();
        let house: super::super::Item =
            serde_json::from_str(r#"{"kind":"house","area":"bay","id":"home","yaw":1.57079633}"#)
                .unwrap();
        l.blocks.insert("bay".into(), vec![house.bounds(false)]);
        l.data.objects.insert(house.id.clone(), house);
        let front = Vec2::new(5., 0.);
        l.request_approach("bay", front, "home", Vec2::ZERO, R, land());
        let direct = l.poll_path().unwrap();
        assert_eq!(direct.len(), 1);
        assert!(direct[0].distance(Vec2::new(3.04, 0.)) < 0.01);
        let back = Vec2::new(-3., 0.);
        assert!(!l.in_reach("bay", back, "home", Vec2::ZERO));
        l.request_approach("bay", back, "home", Vec2::ZERO, R, land());
        let detour = wait(&mut l);
        let end = *detour.last().unwrap();
        sweep(&l, back, &detour, end);
        assert!(end.x > 2.5 && l.in_reach("bay", end, "home", Vec2::ZERO));
    }

    #[test]
    fn closed_door_then_reopened_portal_and_superseding_click() {
        let mut l = Layout::default();
        let mut fence = vec![
            block(0., -2., 4., 0.16),
            block(-2., 0., 0.16, 4.),
            block(2., 0., 0.16, 4.),
            block(-1.5, 2., 1., 0.16),
            block(1.5, 2., 1., 0.16),
        ];
        fence.push(block(0., 2., 2., 0.16));
        l.blocks.insert("bay".into(), fence.clone());
        let from = Vec2::new(-2.9, 0.1);
        let to = Vec2::ZERO;
        l.request_path("bay", from, to, R, land());
        assert!(wait(&mut l).is_empty());
        // Enlarge the empty space outside the fence to exercise the
        // unreachable-component probe before expanding a whole island.
        l.request_path(
            "bay",
            from,
            to,
            R,
            land().into_iter().map(|p| p * 3.9).collect(),
        );
        assert!(wait(&mut l).is_empty());
        for _ in 0..10 {
            l.request_path("bay", from, to, R, land());
            l.cancel_path();
        }
        assert_eq!(l.poll_path(), None);
        fence.pop();
        fence.push(block(-0.849, 2., 0.302, 0.21));
        fence.push(block(0.849, 2., 0.302, 0.21));
        l.blocks.insert("bay".into(), fence);
        l.request_path("bay", from, to, R, land());
        let route = wait(&mut l);
        sweep(&l, from, &route, to);
    }

    #[test]
    fn shore_turns_at_the_jetty_entrance() {
        let mut l = Layout::default();
        let coast = [
            (-6., -4.),
            (6., -4.),
            (6., 3.),
            (0.82, 3.),
            (0.82, 5.),
            (1.71, 5.),
            (1.71, 7.),
            (-1.71, 7.),
            (-1.71, 5.),
            (-0.82, 5.),
            (-0.82, 3.),
            (-6., 3.),
        ]
        .map(Vec2::from)
        .to_vec();
        let from = Vec2::new(4., 2.2);
        let target = Vec2::new(-1.47, 6.);
        l.request_path("bay", from, target, R, coast.clone());
        let path = wait(&mut l);
        assert!(path.len() >= 2, "{path:?}");
        let mut pos = from;
        for p in path {
            for i in 0..64 {
                let q = pos.lerp(p, i as f32 / 64.);
                assert!(q.y <= 3. || q.x.abs() <= 0.82 || (q.y >= 5. && q.x.abs() <= 1.71));
            }
            pos = p;
        }
        assert_eq!(pos, target);
    }
}
