//! Read-only mesh inspection. The only input is an island asset ID. The
//! renderer receives a bounded stream of little-endian vectors, never a
//! user-supplied Godot resource, material, script or third-party file path.
use crate::{files, save};
use glam::{DAffine3, DMat3, DMat4, DVec2, DVec3, Vec3};
use quick_xml::{
    Reader,
    events::{BytesStart, Event},
};
use serde_json::{Value, json};
use std::{
    borrow::Cow,
    collections::{HashMap, HashSet},
    fs::{self, File},
    io::{Cursor, Read},
    path::Path,
    sync::{Mutex, TryLockError},
};
use zip::ZipArchive;

type Result<T> = std::result::Result<T, String>;
type Triangle = [DVec3; 3];

const MB: u64 = 1024 * 1024;
const MAX_BYTES: u64 = 64 * MB;
const MAX_XML: u64 = 96 * MB;
const MAX_FACES: usize = 500_000;
const MINI_FACES: usize = 1200;
const MAX_POINTS: usize = 1_000_000;
const MAX_OBJECTS: usize = 8_192;
const MAX_COMPONENTS: usize = 32_768;
const MAX_FILES: usize = 512;
const LARGE: &str = "This mesh is too large. Use at most 500,000 triangles and 64 MB.";
const BAD: &str = "The geometry is incomplete or contains invalid coordinates.";
const XML_BAD: &str = "This 3MF has invalid or unsupported geometry.";
const NO_MODEL: &str = "No usable triangles were found in this model.";
static WORKER: Mutex<()> = Mutex::new(());

pub fn execute(root: &Path, args: &Value) -> Result<Value> {
    // A global ceiling also applies when a player opens several models quickly.
    let _guard = match WORKER.try_lock() {
        Ok(guard) => guard,
        Err(TryLockError::Poisoned(e)) => e.into_inner(),
        Err(TryLockError::WouldBlock) => {
            return Err("Another model is still loading. Try again shortly.".into());
        }
    };
    let id = args["asset"]
        .as_str()
        .ok_or("Choose a model on the island.")?;
    let path = files::file_path(root, id)?;
    let here = root
        .canonicalize()
        .map_err(|_| "The island folder is missing.")?;
    let path = path.canonicalize().map_err(|_| "This model is missing.")?;
    if path.parent() != Some(here.join("Objects").join(id).join("content").as_path()) {
        return Err("Use an imported model from the island.".into());
    }
    let format = path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_uppercase();
    if !matches!(format.as_str(), "STL" | "OBJ" | "3MF") {
        return Err("Model Studio opens STL, OBJ and 3MF meshes. This file is still safe in your inventory.".into());
    }
    let file = File::open(&path).map_err(|_| "Couldn’t read this model.")?;
    if file.metadata().map_err(|_| BAD)?.len() > MAX_BYTES {
        return Err(LARGE.into());
    }
    let mut data = Vec::new();
    file.take(MAX_BYTES + 1)
        .read_to_end(&mut data)
        .map_err(|_| BAD)?;
    if data.len() as u64 > MAX_BYTES {
        return Err(LARGE.into());
    }
    let mesh = match format.as_str() {
        "STL" => stl(&data)?,
        "OBJ" => obj(&data)?,
        _ => package(&data)?,
    };
    drop(data);
    let only_mini = args["miniature"].as_bool().unwrap_or(false);
    let tiny = mesh.miniature();
    let prepared = if only_mini { None } else { Some(mesh.pack()?) };
    let dir = here.join("Preview").join("Models");
    fs::create_dir_all(&dir).map_err(|_| "Couldn’t create a model preview.")?;
    if dir.canonicalize().ok().as_deref() != Some(dir.as_path()) {
        return Err("The preview directory is not local to this island.".into());
    }
    let preview = root.join("Preview").join("Models");
    let mounted =
        tiny.is_ok_and(|bytes| save::atomic(&preview.join(format!("{id}.mini")), &bytes).is_ok());
    let Some((mut report, vertices)) = prepared else {
        return Ok(json!({"miniature":mounted}));
    };
    report["miniature"] = json!(mounted);
    // Use the ordinary path spelling so Godot can open it on Windows.
    let output = preview.join(format!("{id}.positions"));
    save::atomic(&output, &vertices).map_err(|_| "Couldn’t save the temporary model preview.")?;
    report["format"] = json!(format);
    report["geometry"] = json!(output);
    report["unitless"] = json!(format != "3MF");
    Ok(report)
}

#[derive(Default)]
struct Mesh {
    faces: Vec<Triangle>,
}

fn point_ok(v: DVec3) -> bool {
    v.is_finite() && v.abs().max_element() <= 1e9
}

impl Mesh {
    fn push(&mut self, face: Triangle) -> Result<()> {
        if self.faces.len() >= MAX_FACES {
            return Err(LARGE.into());
        }
        if !face.iter().copied().all(point_ok) {
            return Err(BAD.into());
        }
        self.faces.push(face);
        Ok(())
    }

    // Furniture, hand and shelf displays share a small inert cache. The
    // studio alone sees the original triangles. Pre-cluster only dense files
    // and leave fine edge placement to a bounded quadric simplification.
    fn miniature(&self) -> Result<Vec<u8>> {
        let reduced = if self.faces.len() > 24_000 {
            Some(self.cluster(24_000, 72)?)
        } else {
            None
        };
        let source = reduced.as_ref().unwrap_or(self);
        let small = if source.faces.len() <= MINI_FACES {
            Mesh {
                faces: source.faces.clone(),
            }
        } else {
            match source.simplify() {
                Some(simplified) => simplified,
                None => source.cluster(MINI_FACES, 24)?,
            }
        };
        let (_, bytes) = small.pack()?;
        let mut out = Vec::with_capacity(4 + bytes.len());
        out.extend_from_slice(b"PBM1");
        out.extend(bytes);
        Ok(out)
    }

    fn cluster(&self, budget: usize, mut divisions: usize) -> Result<Self> {
        let mut low = DVec3::splat(f64::INFINITY);
        let mut high = DVec3::splat(f64::NEG_INFINITY);
        for &point in self.faces.iter().flatten() {
            low = low.min(point);
            high = high.max(point);
        }
        let side = (high - low).max_element();
        if side <= 1e-10 {
            return Err(NO_MODEL.into());
        }

        loop {
            let width = divisions + 1;
            let ratio = divisions as f64 / side;
            let mut cells = vec![(DVec3::ZERO, 0u32); width.pow(3)];
            let mut unique = HashSet::new();
            let mut triangles = Vec::new();
            for face in &self.faces {
                let keys = face.map(|p| {
                    let xyz = ((p - low) * ratio).round().as_uvec3();
                    let key = (xyz.x as usize * width + xyz.y as usize) * width + xyz.z as usize;
                    cells[key].0 += p;
                    cells[key].1 += 1;
                    key
                });
                let mut sorted = keys;
                sorted.sort_unstable();
                if sorted[0] == sorted[1] || sorted[1] == sorted[2] || !unique.insert(sorted) {
                    continue;
                }
                triangles.push(keys);
                if triangles.len() > budget * 4 {
                    break;
                }
            }
            if triangles.len() <= budget {
                let faces = triangles
                    .into_iter()
                    .map(|face| {
                        face.map(|key| {
                            let (sum, count) = cells[key];
                            sum / count as f64
                        })
                    })
                    .collect();
                return Ok(Mesh { faces });
            }
            // The grid has only eight cells at resolution one, so even
            // a cloud of disconnected triangles has a hard upper bound.
            let estimate = (budget as f64 / triangles.len() as f64).sqrt();
            divisions = (divisions - 1)
                .min((divisions as f64 * estimate).round() as usize)
                .max(1);
        }
    }

    // Sum squared distances to the adjacent planes, with an extra plane
    // across each open edge to preserve paper-thin outlines. A pass only
    // contracts disjoint pairs. Checking incident faces suppresses foldovers.
    fn simplify(&self) -> Option<Mesh> {
        let mut vertices = Vec::new();
        let mut faces = Vec::new();
        let mut unique = HashMap::new();
        let mut low = DVec3::splat(f64::INFINITY);
        let mut high = DVec3::splat(f64::NEG_INFINITY);
        for triangle in &self.faces {
            let ids = triangle.map(|p| {
                let key = p.to_array().map(|x| if x == 0. { 0 } else { x.to_bits() });
                *unique.entry(key).or_insert_with(|| {
                    low = low.min(p);
                    high = high.max(p);
                    vertices.push(p);
                    vertices.len() - 1
                })
            });
            faces.push(ids);
        }
        let longest = (high - low).max_element();
        if longest <= 1e-10 {
            return None;
        }
        for p in &mut vertices {
            *p = (*p - low) / longest
        }
        faces.retain(|tri| {
            let [a, b, c] = tri.map(|i| vertices[i]);
            (b - a).cross(c - a).length_squared() > 1e-30
        });
        let mut cost = vec![DMat4::ZERO; vertices.len()];
        let plane = |n: DVec3, at: DVec3| {
            let p = n.extend(-n.dot(at));
            DMat4::from_cols(p * p.x, p * p.y, p * p.z, p * p.w)
        };
        let mut border = HashMap::new();
        for &tri in &faces {
            let [a, b, c] = tri.map(|i| vertices[i]);
            let normal = (b - a).cross(c - a);
            let n = normal.normalize();
            let q = plane(n, a) * normal.length().sqrt();
            for (i, &x) in tri.iter().enumerate() {
                cost[x] += q;
                let y = tri[(i + 1) % 3];
                border
                    .entry((x.min(y), x.max(y)))
                    .and_modify(|v| *v = None)
                    .or_insert(Some(n));
            }
        }
        for ((a, b), normal) in border {
            if let Some(n) = normal {
                let side = vertices[b] - vertices[a];
                let bound =
                    plane(side.cross(n).normalize_or_zero(), vertices[a]) * (side.length() * 8.);
                cost[a] += bound;
                cost[b] += bound;
            }
        }
        for _ in 0..18 {
            if faces.len() <= MINI_FACES {
                return Some(Mesh {
                    faces: faces
                        .into_iter()
                        .map(|tri| tri.map(|i| vertices[i]))
                        .collect(),
                });
            }
            let mut incident = vec![Vec::new(); vertices.len()];
            let mut candidates = Vec::with_capacity(faces.len() * 2);
            let mut seen = HashSet::new();
            for &tri in &faces {
                for (i, &x) in tri.iter().enumerate() {
                    incident[x].push(tri);
                    let y = tri[(i + 1) % 3];
                    let (a, b) = (x.min(y), x.max(y));
                    if !seen.insert((a, b)) {
                        continue;
                    }
                    let q = cost[a] + cost[b];
                    let start = vertices[a].extend(1.);
                    let edge = (vertices[b] - vertices[a]).extend(0.);
                    let gradient = q * edge;
                    let squared = edge.dot(gradient);
                    let t = if squared > 1e-16 {
                        (-start.dot(gradient) / squared).clamp(0., 1.)
                    } else {
                        0.5
                    };
                    let aim = start + t * edge;
                    let error = aim.dot(q * aim).max(0.) + edge.length_squared() * 0.000025;
                    candidates.push((error, a, b, aim.truncate()));
                }
            }
            candidates.sort_unstable_by(|a, b| a.0.total_cmp(&b.0));
            let mut taken = vec![false; vertices.len()];
            let mut links: Vec<_> = (0..vertices.len()).collect();
            let mut remaining = faces.len();
            for (_, a, b, aim) in candidates {
                if remaining <= MINI_FACES {
                    break;
                }
                if taken[a] || taken[b] || incident[a].len() + incident[b].len() > 80 {
                    continue;
                }
                let mut lost = 0;
                let valid = incident[a].iter().chain(&incident[b]).all(|tri| {
                    let ids = tri.map(|i| links[i]);
                    if ids[0] == ids[1] || ids[1] == ids[2] || ids[2] == ids[0] {
                        return true;
                    }
                    if ids.contains(&a) && ids.contains(&b) {
                        lost += 1;
                        return true;
                    }
                    let [p, q, r] = ids.map(|i| vertices[i]);
                    let [x, y, z] = ids.map(|i| if i == a || i == b { aim } else { vertices[i] });
                    let before = (q - p).cross(r - p);
                    let after = (y - x).cross(z - x);
                    before.dot(after) > 0.25 * before.length() * after.length()
                });
                if !valid || !matches!(lost, 2 | 4) {
                    continue;
                }
                remaining -= lost / 2;
                vertices[a] = aim;
                links[b] = a;
                taken[a] = true;
                taken[b] = true;
                cost[a] = cost[a] + cost[b];
            }
            if remaining == faces.len() {
                break;
            }
            faces.retain_mut(|tri| {
                *tri = tri.map(|i| links[i]);
                tri[0] != tri[1] && tri[1] != tri[2] && tri[2] != tri[0]
            });
        }
        None
    }

    fn pack(mut self) -> Result<(Value, Vec<u8>)> {
        let before = self.faces.len();
        self.faces
            .retain(|[a, b, c]| (*b - *a).cross(*c - *a).length_squared() > 0.);
        let count = self.faces.len();
        if count == 0 {
            return Err(NO_MODEL.into());
        }
        let mut low = DVec3::splat(f64::INFINITY);
        let mut high = DVec3::splat(f64::NEG_INFINITY);
        for p in self.faces.iter().flatten() {
            low = low.min(*p);
            high = high.max(*p);
        }
        let size = high - low;
        if size.max_element() <= 1e-10 {
            return Err(NO_MODEL.into());
        }
        let center = (high + low) * 0.5;
        let scale = 2. / size.max_element();
        let mut bytes = Vec::with_capacity(count * 72);
        let mut smooth = Normals::new(count);
        let mut ids = HashMap::<[u64; 3], u32>::with_capacity(count / 2);
        let mut edges = Vec::with_capacity(count * 3);
        let (mut area, mut volume) = (0., 0.);
        for (index, face) in self.faces.into_iter().enumerate() {
            let [a, b, c] = face;
            let normal = (b - a).cross(c - a);
            let vector_len = normal.length();
            area += vector_len * 0.5;
            smooth.add(face, (normal / vector_len).as_vec3(), vector_len);
            // Subtracting the centre reduces cancellation for translated parts.
            volume += (a - center).dot((b - center).cross(c - center)) / 6.;
            let indices = face.map(|p| {
                let key = p.to_array().map(|x| if x == 0. { 0 } else { x.to_bits() });
                let next = ids.len() as u32;
                *ids.entry(key).or_insert(next)
            });
            for i in 0..3 {
                let (a, b) = (indices[i], indices[(i + 1) % 3]);
                let edge = ((a.min(b) as u64) << 32) | ((a.max(b) as u64) << 1) | u64::from(a > b);
                edges.push((edge, (index * 3 + i) as u32));
            }
            // CAD Z-up -> Godot Y-up, then reverse the triangle for the
            // renderer’s clockwise front faces. Preserve raw XYZ in the report.
            for point in [a, c, b] {
                let p = (point - center) * scale;
                for value in [p.x, p.z, -p.y] {
                    bytes.extend_from_slice(&(value as f32).to_le_bytes());
                }
            }
        }
        // A pair of opposite directed edges must occur exactly once. Open
        // meshes, winding errors and non-manifold seams have no volume label.
        let vertices = ids.len();
        drop(ids);
        edges.sort_unstable();
        let mut closed = true;
        for shared in edges.chunk_by(|a, b| a.0 >> 1 == b.0 >> 1) {
            if shared.len() == 2 && shared[0].0 + 1 == shared[1].0 {
                smooth.pair(shared[0].1 as usize, shared[1].1 as usize);
            } else {
                closed = false;
            }
        }
        drop(edges);
        smooth.append(&mut bytes);
        let solid = closed && volume.abs() > 0.;
        let report = json!({"dimensions":size.to_array(),"area":area,"vertices":vertices,"normals":true,
            "volume":solid.then_some(volume.abs()),"closed":closed,"triangles":count,"discarded":before-count});
        Ok((report, bytes))
    }
}

// Each welded corner has its own shading fan. Only adjacent, consistently
// wound faces that meet below 45 degrees can share normals. Union by size
// keeps a pole with many incident triangles linear in memory and near-linear
// in time. Weight by corner angle to avoid a bias across split quads.
struct Normals {
    faces: Vec<Vec3>,
    sums: Vec<Vec3>,
    links: Vec<i32>,
}
impl Normals {
    fn new(count: usize) -> Self {
        Self {
            faces: Vec::with_capacity(count),
            sums: Vec::with_capacity(count * 3),
            links: vec![-1; count * 3],
        }
    }
    fn add(&mut self, [a, b, c]: Triangle, n: Vec3, cross: f64) {
        self.faces.push(n);
        for dot in [(b - a).dot(c - a), (c - b).dot(a - b), (a - c).dot(b - c)] {
            self.sums.push(n * cross.atan2(dot) as f32);
        }
    }
    fn root(&self, mut i: usize) -> usize {
        while self.links[i] >= 0 {
            i = self.links[i] as usize
        }
        i
    }
    fn join(&mut self, a: usize, b: usize) {
        let (mut a, mut b) = (self.root(a), self.root(b));
        if a == b {
            return;
        }
        if self.links[a] > self.links[b] {
            std::mem::swap(&mut a, &mut b)
        }
        self.links[a] += self.links[b];
        self.links[b] = a as i32;
        self.sums[a] = self.sums[a] + self.sums[b];
    }
    fn pair(&mut self, a: usize, b: usize) {
        if self.faces[a / 3].dot(self.faces[b / 3]) > std::f32::consts::FRAC_1_SQRT_2 {
            let next = |i: usize| if i % 3 == 2 { i - 2 } else { i + 1 };
            self.join(a, next(b));
            self.join(next(a), b);
        }
    }
    fn append(self, bytes: &mut Vec<u8>) {
        for (i, face) in self.faces.iter().enumerate() {
            for j in [0, 2, 1] {
                let v = self.sums[self.root(i * 3 + j)]
                    .try_normalize()
                    .unwrap_or(*face);
                for value in [v.x, v.z, -v.y] {
                    bytes.extend_from_slice(&value.to_le_bytes())
                }
            }
        }
    }
}

fn scalar(s: &str) -> Result<f64> {
    let v = s.parse::<f64>().map_err(|_| BAD)?;
    if !v.is_finite() || v.abs() > 1e9 {
        return Err(BAD.into());
    }
    Ok(v)
}

fn triple<'a>(mut values: impl Iterator<Item = &'a str>) -> Result<DVec3> {
    Ok(DVec3::new(
        scalar(values.next().ok_or(BAD)?)?,
        scalar(values.next().ok_or(BAD)?)?,
        scalar(values.next().ok_or(BAD)?)?,
    ))
}

fn stl(data: &[u8]) -> Result<Mesh> {
    let mut mesh = Mesh::default();
    // Binary STL headers can also start with "solid". Test the complete
    // counted record layout before trying to interpret text.
    if data.len() >= 84 {
        let n = u32::from_le_bytes(data[80..84].try_into().unwrap()) as usize;
        if data.len() - 84 == n.saturating_mul(50) {
            if n > MAX_FACES {
                return Err(LARGE.into());
            }
            mesh.faces.reserve(n);
            for record in data[84..].as_chunks::<50>().0 {
                let f =
                    |at: usize| f32::from_le_bytes(record[at..at + 4].try_into().unwrap()) as f64;
                let p = |at: usize| DVec3::new(f(at), f(at + 4), f(at + 8));
                mesh.push([p(12), p(24), p(36)])?;
            }
            return Ok(mesh);
        }
    }
    let raw = std::str::from_utf8(data)
        .map_err(|_| BAD)?
        .trim_start_matches('\u{feff}');
    let mut face = [DVec3::ZERO; 3];
    let mut within = false;
    let mut used = 0;
    for line in raw.lines() {
        if line.len() > 65_536 {
            return Err(BAD.into());
        }
        let mut words = line.split_ascii_whitespace();
        let Some(op) = words.next() else { continue };
        if op.eq_ignore_ascii_case("facet") && !within {
            within = true;
            used = 0;
        } else if op.eq_ignore_ascii_case("vertex") && within && used < 3 {
            face[used] = triple(words)?;
            used += 1;
        } else if op.eq_ignore_ascii_case("endfacet") && within && used == 3 {
            mesh.push(face)?;
            within = false;
        } else if !["solid", "endsolid", "outer", "endloop"]
            .iter()
            .any(|k| op.eq_ignore_ascii_case(k))
        {
            return Err(BAD.into());
        }
    }
    if within {
        return Err(BAD.into());
    }
    Ok(mesh)
}

fn obj(data: &[u8]) -> Result<Mesh> {
    let mut vertices = Vec::new();
    let mut mesh = Mesh::default();
    let mut budget = 8_000_000usize;
    let raw = std::str::from_utf8(data)
        .map_err(|_| BAD)?
        .trim_start_matches('\u{feff}');
    for line in raw.lines() {
        if line.len() > 65_536 {
            return Err(BAD.into());
        }
        let mut words = line
            .split('#')
            .next()
            .unwrap_or("")
            .split_ascii_whitespace();
        match words.next() {
            Some("v") => {
                if vertices.len() >= MAX_POINTS {
                    return Err(LARGE.into());
                }
                vertices.push(triple(words)?)
            }
            Some("f") => {
                let mut face = Vec::with_capacity(4);
                for atom in words {
                    if face.len() >= 256 {
                        return Err(LARGE.into());
                    }
                    let raw = atom
                        .split('/')
                        .next()
                        .unwrap_or("")
                        .parse::<i32>()
                        .map_err(|_| BAD)?;
                    let id = match raw {
                        1.. => raw as usize - 1,
                        0 => return Err(BAD.into()),
                        _ => vertices
                            .len()
                            .checked_sub(raw.unsigned_abs() as usize)
                            .ok_or(BAD)?,
                    };
                    face.push(*vertices.get(id).ok_or(BAD)?);
                }
                polygon(&mut mesh, face, &mut budget)?;
            }
            // No material library, texture, shell call or reference is resolved.
            _ => {}
        }
    }
    Ok(mesh)
}

fn cross(a: DVec2, b: DVec2, c: DVec2) -> f64 {
    (b - a).perp_dot(c - a)
}

fn polygon(mesh: &mut Mesh, mut points: Vec<DVec3>, budget: &mut usize) -> Result<()> {
    points.dedup();
    if points.len() > 3 && points.first() == points.last() {
        points.pop();
    }
    if points.len() < 3 {
        return Err(BAD.into());
    }
    if points.len() == 3 {
        return mesh.push([points[0], points[1], points[2]]);
    }
    // Project onto the dominant plane and remove interior ears. A triangle
    // fan would span the empty side of a concave outline.
    let mut normal = DVec3::ZERO;
    for i in 1..points.len() - 1 {
        normal += (points[i] - points[0]).cross(points[i + 1] - points[0]);
    }
    let axis = normal.abs().max_position();
    if normal[axis] == 0. {
        return Err(BAD.into());
    }
    let sign = normal[axis].signum();
    let projected: Vec<_> = points
        .iter()
        .map(|v| DVec2::new(v[(axis + 1) % 3], v[(axis + 2) % 3]))
        .collect();
    let mut ring: Vec<_> = (0..points.len()).collect();
    while ring.len() > 3 {
        let mut ear = None;
        for i in 0..ring.len() {
            *budget = budget.checked_sub(ring.len()).ok_or(LARGE)?;
            let a = ring[(i + ring.len() - 1) % ring.len()];
            let b = ring[i];
            let c = ring[(i + 1) % ring.len()];
            let (pa, pb, pc) = (projected[a], projected[b], projected[c]);
            if sign * cross(pa, pb, pc) <= 0. {
                continue;
            }
            let inside = ring.iter().any(|&j| {
                j != a
                    && j != b
                    && j != c
                    && sign * cross(pa, pb, projected[j]) >= 0.
                    && sign * cross(pb, pc, projected[j]) >= 0.
                    && sign * cross(pc, pa, projected[j]) >= 0.
            });
            if !inside {
                mesh.push([points[a], points[b], points[c]])?;
                ear = Some(i);
                break;
            }
        }
        ring.remove(ear.ok_or("This OBJ contains an invalid polygon.")?);
    }
    mesh.push([points[ring[0]], points[ring[1]], points[ring[2]]])
}

#[derive(Default)]
struct Quota {
    points: usize,
    faces: usize,
    objects: usize,
    components: usize,
}

struct Reference {
    file: String,
    id: u32,
    local: DAffine3,
}
#[derive(Default)]
struct Part {
    points: Vec<DVec3>,
    faces: Vec<[u32; 3]>,
    children: Vec<Reference>,
}
struct Document {
    scale: f64,
    parts: HashMap<u32, Part>,
    build: Vec<Reference>,
}

fn number(raw: Option<&str>) -> Result<u32> {
    raw.ok_or(XML_BAD)?
        .parse::<u32>()
        .map_err(|_| XML_BAD.into())
}

// Read only the handful of numeric or internal part attributes we understand.
// A namespace prefix is immaterial to the production extension's p:path.
fn fields<'a, const N: usize>(
    tag: &'a BytesStart<'_>,
    keys: [&[u8]; N],
) -> Result<[Option<&'a str>; N]> {
    let mut out = [None; N];
    if tag.len() > 32768 {
        return Err(XML_BAD.into());
    }
    for (i, a) in tag.attributes().with_checks(false).enumerate() {
        if i >= 64 {
            return Err(XML_BAD.into());
        }
        let attr = a.map_err(|_| XML_BAD)?;
        let Some(j) = keys
            .iter()
            .position(|name| *name == attr.key.local_name().as_ref())
        else {
            continue;
        };
        let Cow::Borrowed(value) = attr.value else {
            return Err(XML_BAD.into());
        };
        if out[j].is_some() || value.len() > 512 || value.contains(&b'&') {
            return Err(XML_BAD.into());
        }
        out[j] = Some(std::str::from_utf8(value).map_err(|_| XML_BAD)?.trim());
    }
    Ok(out)
}

fn length_unit(value: Option<&str>) -> Result<f64> {
    match value.unwrap_or("millimeter") {
        "micron" => Ok(0.001),
        "millimeter" => Ok(1.),
        "centimeter" => Ok(10.),
        "inch" => Ok(25.4),
        "foot" => Ok(304.8),
        "meter" => Ok(1000.),
        _ => Err("Unsupported 3MF length unit.".into()),
    }
}

fn internal_name(raw: &str) -> Result<String> {
    let key = raw.strip_prefix('/').unwrap_or(raw);
    if key.len() > 256
        || key.chars().any(|c| c.is_control() || "\\:#%?".contains(c))
        || key.split('/').any(|s| matches!(s, "" | "." | ".."))
    {
        return Err("Only internal 3MF model parts can be opened.".into());
    }
    let key = key.to_ascii_lowercase();
    if !key.starts_with("3d/") || !key.ends_with(".model") {
        return Err(XML_BAD.into());
    }
    Ok(key)
}

fn reference(tag: &BytesStart<'_>, file: &str, quota: &mut Quota) -> Result<Reference> {
    quota.components += 1;
    if quota.components > MAX_COMPONENTS {
        return Err(LARGE.into());
    }
    let [object, path, transform] = fields(tag, [b"objectid", b"path", b"transform"])?;
    let file = match path {
        None => file.to_owned(),
        Some(p) if p.starts_with('/') || p.starts_with("3D/") || p.starts_with("3d/") => {
            internal_name(p)?
        }
        Some(p) => internal_name(&format!("{}/{p}", file.rsplit_once('/').ok_or(XML_BAD)?.0))?,
    };
    let local = if let Some(raw) = transform {
        // 3MF stores the three transformed basis rows followed by translation.
        let mut values = raw.split_ascii_whitespace();
        let matrix3 = DMat3::from_cols(
            triple(&mut values)?,
            triple(&mut values)?,
            triple(&mut values)?,
        );
        let translation = triple(&mut values)?;
        if values.next().is_some() || matrix3.determinant() == 0. {
            return Err(XML_BAD.into());
        }
        DAffine3 {
            matrix3,
            translation,
        }
    } else {
        DAffine3::IDENTITY
    };
    Ok(Reference {
        file,
        id: number(object)?,
        local,
    })
}

#[derive(Copy, Clone, PartialEq)]
enum Tag {
    Root,
    Model,
    Resources,
    Object,
    Geometry,
    Points,
    Faces,
    Children,
    Build,
    Other,
}

fn document(file: &str, input: &[u8], quota: &mut Quota) -> Result<Document> {
    use Tag::*;
    let mut out = Document {
        scale: 1.,
        parts: HashMap::new(),
        build: Vec::new(),
    };
    let mut reader = Reader::from_reader(input);
    let mut stack = vec![Root];
    let mut seen = false;
    let mut current: Option<(u32, Part)> = None;
    loop {
        let event = reader.read_event().map_err(|_| XML_BAD)?;
        let open = matches!(event, Event::Start(_));
        let tag = match event {
            Event::Eof => break,
            Event::DocType(_) => return Err(XML_BAD.into()),
            Event::End(_) => {
                if stack.len() < 2 {
                    return Err(XML_BAD.into());
                }
                if stack.pop() == Some(Object) {
                    let (key, part) = current.take().ok_or(XML_BAD)?;
                    if out.parts.insert(key, part).is_some() {
                        return Err(XML_BAD.into());
                    }
                }
                continue;
            }
            Event::Start(tag) | Event::Empty(tag) => tag,
            _ => continue,
        };
        if stack.len() > 64 {
            return Err(XML_BAD.into());
        }
        let kind = match (*stack.last().ok_or(XML_BAD)?, tag.local_name().as_ref()) {
            (Root, b"model") if !seen => {
                seen = true;
                out.scale = length_unit(fields(&tag, [b"unit"])?[0])?;
                Model
            }
            (Root, _) => return Err(XML_BAD.into()),
            (Model, b"resources") => Resources,
            (Model, b"build") => Build,
            (Resources, b"object") if open => {
                quota.objects += 1;
                if quota.objects > MAX_OBJECTS {
                    return Err(LARGE.into());
                }
                let id = number(fields(&tag, [b"id"])?[0])?;
                current = Some((id, Part::default()));
                Object
            }
            (Object, b"mesh") => Geometry,
            (Object, b"components") => Children,
            (Geometry, b"vertices") => Points,
            (Geometry, b"triangles") => Faces,
            (Points, b"vertex") => {
                quota.points += 1;
                if quota.points > MAX_POINTS {
                    return Err(LARGE.into());
                }
                let [x, y, z] = fields(&tag, [b"x", b"y", b"z"])?;
                current.as_mut().ok_or(XML_BAD)?.1.points.push(DVec3::new(
                    scalar(x.ok_or(XML_BAD)?)?,
                    scalar(y.ok_or(XML_BAD)?)?,
                    scalar(z.ok_or(XML_BAD)?)?,
                ));
                Other
            }
            (Faces, b"triangle") => {
                quota.faces += 1;
                if quota.faces > MAX_FACES {
                    return Err(LARGE.into());
                }
                let [a, b, c] = fields(&tag, [b"v1", b"v2", b"v3"])?;
                current
                    .as_mut()
                    .ok_or(XML_BAD)?
                    .1
                    .faces
                    .push([number(a)?, number(b)?, number(c)?]);
                Other
            }
            (Children, b"component") => {
                current
                    .as_mut()
                    .ok_or(XML_BAD)?
                    .1
                    .children
                    .push(reference(&tag, file, quota)?);
                Other
            }
            (Build, b"item") => {
                out.build.push(reference(&tag, file, quota)?);
                Other
            }
            _ => Other,
        };
        if open {
            stack.push(kind)
        }
    }
    if stack.len() != 1 || !seen {
        return Err(XML_BAD.into());
    }
    Ok(out)
}

fn visit(
    docs: &HashMap<String, Document>,
    mesh: &mut Mesh,
    remaining: &mut usize,
    part: &Reference,
    parent: DAffine3,
    unit: f64,
    depth: usize,
) -> Result<()> {
    if depth >= 32 || *remaining == 0 {
        return Err("The 3MF assembly is cyclic or too deep.".into());
    }
    *remaining -= 1;
    let doc = docs.get(&part.file).ok_or(XML_BAD)?;
    let obj = doc.parts.get(&part.id).ok_or(XML_BAD)?;
    let world = parent * part.local * DAffine3::from_scale(DVec3::splat(doc.scale / unit));
    if !world.is_finite() {
        return Err(BAD.into());
    }
    let mirrored = world.matrix3.determinant() < 0.;
    for face in &obj.faces {
        let p = |i: u32| {
            obj.points
                .get(i as usize)
                .map(|v| world.transform_point3(*v))
                .ok_or(XML_BAD)
        };
        let [a, b, c] = *face;
        mesh.push(if mirrored {
            [p(a)?, p(c)?, p(b)?]
        } else {
            [p(a)?, p(b)?, p(c)?]
        })?;
    }
    for child in &obj.children {
        visit(docs, mesh, remaining, child, world, doc.scale, depth + 1)?;
    }
    Ok(())
}

fn package(data: &[u8]) -> Result<Mesh> {
    // Restrict directory size before the ZIP reader allocates an index. A
    // ZIP64 build cannot be needed within this viewer's input budget.
    let tail = &data[data.len().saturating_sub(65_557)..];
    let end = tail
        .windows(4)
        .rposition(|x| x == b"PK\x05\x06")
        .ok_or(XML_BAD)?;
    let footer = tail.get(end..end + 22).ok_or(XML_BAD)?;
    if u16::from_le_bytes([footer[10], footer[11]]) as usize > MAX_FILES {
        return Err(LARGE.into());
    }
    let mut archive = ZipArchive::new(Cursor::new(data)).map_err(|_| XML_BAD)?;
    if archive.len() > MAX_FILES {
        return Err(LARGE.into());
    }
    let mut quota = Quota::default();
    let mut budget = MAX_XML;
    let mut documents = HashMap::new();
    for i in 0..archive.len() {
        let path = archive
            .by_index_raw(i)
            .map_err(|_| XML_BAD)?
            .name()
            .to_owned();
        if !path.to_ascii_lowercase().ends_with(".model") {
            continue;
        }
        let name = internal_name(&path)?;
        let file = archive.by_index(i).map_err(|_| XML_BAD)?;
        if file.is_symlink() || file.encrypted() || !file.is_file() {
            return Err(XML_BAD.into());
        }
        if file.size() > budget || documents.len() >= 128 {
            return Err(LARGE.into());
        }
        let mut xml = Vec::new();
        file.take(budget + 1)
            .read_to_end(&mut xml)
            .map_err(|_| XML_BAD)?;
        budget = budget.checked_sub(xml.len() as u64).ok_or(LARGE)?;
        let doc = document(&name, &xml, &mut quota)?;
        if documents.insert(name, doc).is_some() {
            return Err(XML_BAD.into());
        }
    }
    // Standard and split production packages both have one main build.
    // Unreferenced library objects and slicer thumbnails are never displayed.
    let primary = if documents.contains_key("3d/3dmodel.model") {
        documents.get_mut("3d/3dmodel.model").unwrap()
    } else {
        let mut candidates = documents.values_mut().filter(|d| !d.build.is_empty());
        let doc = candidates.next().ok_or(XML_BAD)?;
        if candidates.next().is_some() {
            return Err(XML_BAD.into());
        }
        doc
    };
    let build = std::mem::take(&mut primary.build);
    let scale = primary.scale;
    let top = DAffine3::from_scale(DVec3::splat(scale));
    let mut remaining = MAX_COMPONENTS;
    let mut mesh = Mesh::default();
    for item in &build {
        visit(&documents, &mut mesh, &mut remaining, item, top, scale, 0)?
    }
    Ok(mesh)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::{ZipWriter, write::SimpleFileOptions};

    const BOX:&[u8]=b"v 0 0 0\nv 10 0 0\nv 10 20 0\nv 0 20 0\nv 0 0 30\nv 10 0 30\nv 10 20 30\nv 0 20 30\nf 4 3 2 1\nf 5 6 7 8\nf 1 2 6 5\nf 2 3 7 6\nf 3 4 8 7\nf 4 1 5 8\n";
    const MESH: &str = r#"<model unit="millimeter"><resources><object id="2"><mesh>
      <vertices><vertex x="0" y="0" z="0"/><vertex x="3" y="0" z="0"/><vertex x="0" y="4" z="0"/></vertices>
      <triangles><triangle v1="0" v2="1" v3="2"/></triangles>
      </mesh></object></resources><build><item objectid="2"/></build></model>"#;

    fn zip(entries: &[(&str, &str)]) -> Vec<u8> {
        let mut writer = ZipWriter::new(Cursor::new(Vec::new()));
        for (path, body) in entries {
            writer
                .start_file(*path, SimpleFileOptions::default())
                .unwrap();
            writer.write_all(body.as_bytes()).unwrap();
        }
        writer.finish().unwrap().into_inner()
    }

    #[test]
    fn real_asset_only_and_private_geometry() {
        let root = tempfile::tempdir().unwrap();
        let ctx = crate::jobs::Context::isolated();
        let saved = files::bring(&ctx, root.path(), "Solid.OBJ", BOX, BOX.len() as u64).unwrap();
        let report = execute(root.path(), &json!({"asset":saved["asset"]})).unwrap();
        assert_eq!(report["format"], "OBJ");
        assert_eq!(report["triangles"], 12);
        assert_eq!(report["vertices"], 8);
        assert_eq!(report["dimensions"], json!([10., 20., 30.]));
        assert_eq!(report["closed"], true);
        assert!((report["volume"].as_f64().unwrap() - 6000.).abs() < 1e-7);
        assert!((report["area"].as_f64().unwrap() - 2200.).abs() < 1e-7);
        assert_eq!(fs::read(saved["path"].as_str().unwrap()).unwrap(), BOX);
        let positions = fs::read(report["geometry"].as_str().unwrap()).unwrap();
        assert_eq!(positions.len(), 12 * 72);
        for value in positions.as_chunks::<4>().0 {
            assert!(f32::from_le_bytes(*value).abs() <= 1.);
        }
        assert_eq!(report["miniature"], true);
        let mini = Path::new(report["geometry"].as_str().unwrap()).with_extension("mini");
        let tiny = fs::read(mini).unwrap();
        assert_eq!(&tiny[..4], b"PBM1");
        assert_eq!(&tiny[4..], positions);
        let only = execute(
            root.path(),
            &json!({"asset":saved["asset"],"miniature":true}),
        )
        .unwrap();
        assert_eq!(only, json!({"miniature":true}));
        assert!(execute(root.path(), &json!({"asset":"../Solid.OBJ"})).is_err());
    }

    #[test]
    fn concave_relative_obj_is_open_and_ignores_references() {
        let model=b"mtllib ../unavailable.mtl\nv 0 0 0\nv 2 0 0\nv 2 2 0\nv 1 1 0\nv 0 2 0\nf -5/1/1 -4/1/1 -3/1 -2 -1";
        let (report, _) = obj(model).unwrap().pack().unwrap();
        assert_eq!(report["triangles"], 3);
        assert_eq!(report["closed"], false);
        assert_eq!(report["area"], 3.);
        assert!(report["volume"].is_null());
    }

    #[test]
    fn binary_solid_header_and_ascii_stl_agree() {
        let ascii=b"solid Panel\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 3 0 0\nvertex 0 4 0\nendloop\nendfacet\nendsolid Panel";
        let mut binary = vec![0u8; 134];
        binary[..5].copy_from_slice(b"solid");
        binary[80] = 1;
        binary[108..112].copy_from_slice(&3f32.to_le_bytes());
        binary[124..128].copy_from_slice(&4f32.to_le_bytes());
        let expected = stl(ascii).unwrap().pack().unwrap();
        assert_eq!(expected.0["area"], 6.);
        assert_eq!(expected, stl(&binary).unwrap().pack().unwrap());
        binary[108..112].copy_from_slice(&f32::NAN.to_le_bytes());
        assert!(stl(&binary).is_err());
        assert!(stl(&binary[..127]).is_err());
    }

    #[test]
    fn build_transform_units_and_local_production_references() {
        let scene = r#"<model unit="inch" xmlns:p="production">
          <resources><object id="1"><components><component p:path="/3D/Objects/A.model" objectid="2"/></components></object></resources>
          <build><item objectid="1"/><item objectid="1" transform="1 0 0 0 1 0 0 0 1 1 0 0"/></build>
        </model>"#;
        let packed = zip(&[
            ("3D/3dmodel.model", scene),
            ("3D/Objects/A.model", MESH),
            ("Metadata/ignored.txt", "unused"),
        ]);
        let (report, bytes) = package(&packed).unwrap().pack().unwrap();
        assert_eq!(report["triangles"], 2);
        assert_eq!(bytes.len(), 144);
        assert!((report["dimensions"][0].as_f64().unwrap() - 28.4).abs() < 1e-8);
        assert!((report["area"].as_f64().unwrap() - 12.).abs() < 1e-8);
        let cm = MESH.replace("millimeter", "centimeter");
        let simple = zip(&[("3D/3dmodel.model", &cm)]);
        let (report, _) = package(&simple).unwrap().pack().unwrap();
        assert_eq!(report["dimensions"], json!([30., 40., 0.]));
    }

    #[test]
    fn reject_broken_or_external_geometry() {
        for bad in [
            MESH.replace("v3=\"2\"","v3=\"9\""),
            format!("<!DOCTYPE x>{MESH}"),
            MESH.replace("<item ","<item path=\"https://invalid.example/mesh.model\" "),
            MESH.replace("<item ","<item path=\"../another.model\" "),
            MESH.replace("<item ","<item transform=\"1 2 3\" "),
            MESH.replace("x=\"3\"","x=\"NaN\""),
            "<model><resources><object id=\"1\"><components><component objectid=\"1\"/></components></object></resources><build><item objectid=\"1\"/></build></model>".into(),
        ]{
            assert!(package(&zip(&[("3D/3dmodel.model",&bad)])).is_err());
        }
        assert!(package(&zip(&[("../outside.model", MESH)])).is_err());
        assert!(obj(b"v 0 0 0\nf 1 2 3").is_err());
        assert!(obj(b"v inf 0 0").is_err());
        assert!(stl(b"solid x\nfacet normal 1 0 0\nvertex 0 0 0\nendfacet").is_err());
    }

    #[test]
    fn neighboring_shallow_surfaces_share_normals_but_creases_stay_crisp() {
        let seam = |z: f64| {
            let text = format!("v 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 -1 {z}\nf 1 2 3\nf 2 1 4");
            let (_, bytes) = obj(text.as_bytes()).unwrap().pack().unwrap();
            let mut normals = Vec::new();
            for point in bytes[72..].as_chunks::<12>().0 {
                let get = |i| f32::from_le_bytes(point[i..i + 4].try_into().unwrap());
                normals.push(Vec3::new(get(0), get(4), get(8)));
            }
            normals
        };
        let smooth = seam(0.5);
        assert_eq!(smooth[0], smooth[5]);
        assert_eq!(smooth[2], smooth[3]);
        assert_ne!(smooth[0], smooth[1]);
        assert!(smooth.iter().all(|v| v.is_normalized()));
        let sharp = seam(2.);
        assert_ne!(sharp[0], sharp[5]);
        assert_eq!(sharp[0], sharp[1]);
        assert!(sharp[3].abs_diff_eq(sharp[5], 1e-6));
    }

    #[test]
    fn bounded_miniature_preserves_a_dense_surface() {
        let mut sheet = Mesh::default();
        let point = |x: f64, y: f64| DVec3::new(x, y, (x / 24.).sin() * 7.);
        for a in 0..160 {
            for b in 0..120 {
                let (x, y) = (a as f64, b as f64);
                let [bl, br, tr, tl] = [
                    point(x, y),
                    point(x + 1., y),
                    point(x + 1., y + 1.),
                    point(x, y + 1.),
                ];
                sheet.push([bl, br, tr]).unwrap();
                sheet.push([bl, tr, tl]).unwrap();
            }
        }
        let reduced = sheet.miniature().unwrap();
        let tiny = (reduced.len() - 4) / 72;
        assert!(tiny <= MINI_FACES && tiny > 300);
        assert_eq!(sheet.faces.len(), 38400);
        let mut low = Vec3::splat(f32::INFINITY);
        let mut high = Vec3::splat(f32::NEG_INFINITY);
        for point in reduced[4..4 + tiny * 36].as_chunks::<12>().0 {
            let get = |i| f32::from_le_bytes(point[i..i + 4].try_into().unwrap());
            let p = Vec3::new(get(0), get(4), get(8));
            assert!(p.is_finite() && p.abs().max_element() <= 1.);
            low = low.min(p);
            high = high.max(p);
        }
        assert!((high - low).abs_diff_eq(Vec3::new(2., 0.175, 1.5), 0.09));
    }

    #[test]
    fn duplicate_or_mixed_winding_has_no_volume() {
        let duplicate = [BOX, b"f 4 3 2 1\n"].concat();
        let (report, _) = obj(&duplicate).unwrap().pack().unwrap();
        assert!(report["volume"].is_null());
        let inverted = String::from_utf8_lossy(BOX).replace("f 4 3 2 1", "f 1 2 3 4");
        let (report, _) = obj(inverted.as_bytes()).unwrap().pack().unwrap();
        assert!(report["volume"].is_null());
    }
}
