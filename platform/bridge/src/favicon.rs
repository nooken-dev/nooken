//! Retrieve site artwork without opening the bookmark or using browser state.
use crate::{jobs::Context, web_url::parse_http};
use base64::{Engine, engine::general_purpose::STANDARD};
use image::{ImageEncoder, RgbaImage};
use regex::Regex;
use serde_json::{Value, json};

use std::{
    io::{Cursor, Read},
    sync::LazyLock,
    time::Duration,
};

use ureq::{Agent, Body, http::Response};
use url::Url;

const HEAD_BYTES: u64 = 128 * 1024;
const ICON_BYTES: u64 = 512 * 1024;
const ICON_SIDE: u32 = 64;

static HEAD_TAGS: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r#"(?is)<!--.*?(?:-->|$)|<(?:script|style)\b[^>]*>.*?(?:</(?:script|style)\s*>|$)|(?P<end></head\s*>|<body\b)|<link\b(?P<attrs>(?:[^>"']|"[^"]*"|'[^']*')*)>"#).unwrap()
});

static ATTRIBUTE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r#"(?i)([a-z_:][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>]+))"#).unwrap());

/// Build the short-lived artwork client. Redirects are checked against the original site in `get`.
fn artwork_agent() -> Agent {
    let configuration = Agent::config_builder()
        .max_redirects(0)
        .timeout_global(Some(Duration::from_secs(4)));
    // The Windows bridge builds native-tls without bundled WebPKI roots.
    #[cfg(windows)]
    let configuration = configuration.tls_config(
        ureq::tls::TlsConfig::builder()
            .provider(ureq::tls::TlsProvider::NativeTls)
            .root_certs(ureq::tls::RootCerts::PlatformVerifier)
            .build(),
    );

    configuration.build().into()
}

/// Return the site's icon as a PNG or an empty object when no usable artwork is available.
pub(crate) fn lookup(context: &Context, address: &str) -> Value {
    let Some(mut origin) = parse_http(address) else { return json!({}) };

    origin.set_path("/");
    origin.set_query(None);
    origin.set_fragment(None);

    let Some(image) = resolve(&artwork_agent(), context, &origin) else {
        return json!({});
    };

    let mut png = Vec::new();

    if image::codecs::png::PngEncoder::new(&mut png)
        .write_image(image.as_raw(), ICON_SIDE, ICON_SIDE, image::ExtendedColorType::Rgba8)
        .is_err()
    {
        return json!({});
    }

    json!({"png": STANDARD.encode(png)})
}

fn resolve(agent: &Agent, context: &Context, origin: &Url) -> Option<RgbaImage> {
    let mut site = origin.clone();

    if let Some((page, mut response)) = get(agent, context, &site, "text/html") {

        site = page;

        let mut head = Vec::new();

        if response.body_mut().as_reader().take(HEAD_BYTES).read_to_end(&mut head).is_ok() {

            let text = String::from_utf8_lossy(&head);

            for icon in declared_icons(&site, &text).take(2) {
                if let Some(image) = read_icon(agent, context, &icon) {
                    return Some(image);
                }
            }

        }

    }

    read_icon(agent, context, &site.join("/favicon.ico").ok()?)
}

// Stay on the site's host, including its conventional www address and HTTP-to-HTTPS upgrades.
fn same_site(from: &Url, to: &Url) -> bool {
    let host = |url: &Url| url.host_str().unwrap_or_default().trim_start_matches("www.").to_owned();

    host(from) == host(to) && (from.scheme() == "http" || to.scheme() == "https") && from.port() == to.port()
}

fn get(agent: &Agent, context: &Context, url: &Url, accept: &str) -> Option<(Url, Response<Body>)> {
    let mut next = url.clone();

    for _ in 0..=2 {

        if context.cancelled() {
            return None;
        }

        let response = agent.get(next.as_str()).header("Accept", accept).call().ok()?;

        if response.status().is_success() {
            return Some((next, response));
        }

        if !response.status().is_redirection() {
            return None;
        }

        let location = response.headers().get("location")?.to_str().ok()?;
        let target = next.join(location).ok()?;

        if parse_http(target.as_str()).is_none() || !same_site(&next, &target) {
            return None;
        }

        next = target;

    }

    None
}

fn declared_icons<'a>(page: &'a Url, head: &'a str) -> impl Iterator<Item = Url> + 'a {
    HEAD_TAGS
        .captures_iter(head)
        .take_while(|tag| tag.name("end").is_none())
        .filter_map(move |tag| {

            let mut rel = "";
            let mut href = "";

            for attr in ATTRIBUTE.captures_iter(tag.name("attrs")?.as_str()) {

                let value = (2..=4).find_map(|index| attr.get(index))?.as_str();

                if attr[1].eq_ignore_ascii_case("rel") {
                    rel = value;
                } else if attr[1].eq_ignore_ascii_case("href") {
                    href = value;
                }

            }

            if href.is_empty() || !rel.split_ascii_whitespace().any(|word| word.eq_ignore_ascii_case("icon")) {
                return None;
            }

            let target = page.join(&quick_xml::escape::unescape(href).ok()?).ok()?;

            (parse_http(target.as_str()).is_some() && same_site(page, &target)).then_some(target)

        })
}

fn read_icon(agent: &Agent, context: &Context, url: &Url) -> Option<RgbaImage> {
    let (_, mut response) = get(agent, context, url, "image/*")?;
    let bytes = response.body_mut().with_config().limit(ICON_BYTES).read_to_vec().ok()?;

    icon_image(&bytes)
}

fn icon_image(bytes: &[u8]) -> Option<RgbaImage> {
    let mut reader = image::ImageReader::new(Cursor::new(bytes)).with_guessed_format().ok()?;

    let bitmap = if reader.format().is_some() {

        let mut limits = image::Limits::default();

        limits.max_image_width = Some(512);
        limits.max_image_height = Some(512);
        limits.max_alloc = Some(8 * 1024 * 1024);
        reader.limits(limits);
        reader.decode().ok()?.thumbnail(ICON_SIDE, ICON_SIDE).to_rgba8()

    } else {
        svg_icon(std::str::from_utf8(bytes).ok()?)?
    };

    if !bitmap.pixels().any(|pixel| pixel[3] > 0) {
        return None;
    }

    let mut square = RgbaImage::new(ICON_SIDE, ICON_SIDE);

    image::imageops::replace(
        &mut square,
        &bitmap,
        i64::from((ICON_SIDE - bitmap.width()) / 2),
        i64::from((ICON_SIDE - bitmap.height()) / 2),
    );
    Some(square)
}

fn svg_icon(text: &str) -> Option<RgbaImage> {
    use resvg::{
        tiny_skia::{Pixmap, Transform},
        usvg::{ImageHrefResolver, Options, Tree},
    };

    let options = Options {
        image_href_resolver: ImageHrefResolver {
            resolve_data: Box::new(|_, _, _| None),
            resolve_string: Box::new(|_, _| None),
        },
        ..Options::default()
    };

    let tree = Tree::from_str(text, &options).ok()?;
    let scale = ICON_SIDE as f32 / tree.size().width().max(tree.size().height());
    let width = (tree.size().width() * scale).round().clamp(1., ICON_SIDE as f32) as u32;
    let height = (tree.size().height() * scale).round().clamp(1., ICON_SIDE as f32) as u32;
    let mut pixmap = Pixmap::new(width, height)?;

    resvg::render(&tree, Transform::from_scale(scale, scale), &mut pixmap.as_mut());

    let pixels = pixmap
        .pixels()
        .iter()
        .flat_map(|pixel| {

            let color = pixel.demultiply();

            [color.red(), color.green(), color.blue(), color.alpha()]

        })
        .collect();

    RgbaImage::from_raw(width, height, pixels)
}

#[cfg(test)]
mod tests {
    use super::*;

    use std::{
        io::{BufRead, BufReader, Write},
        net::TcpListener,
        thread,
    };

    #[cfg(windows)]
    #[test]
    fn artwork_uses_the_windows_certificate_store() {
        let agent = artwork_agent();
        let security = agent.config().tls_config();

        assert_eq!(security.provider(), ureq::tls::TlsProvider::NativeTls);

        assert!(matches!(security.root_certs(), ureq::tls::RootCerts::PlatformVerifier));
    }

    #[test]
    fn reads_the_head_and_uses_the_sites_declared_art() {
        let page = Url::parse("https://www.example.net/welcome/").unwrap();
        let head = r#"<HEAD><!-- é <link rel="icon" href="/ignored.png"> -->
            <script>let sample = '<link rel="icon" href="/ignored.png">';</script>
            <link rel="icon" href="http://localhost/ignored.png">
            <link HREF='marks/site.svg?size=64&amp;mode=day' type="image/svg+xml" REL="shortcut ICON">
            </HEAD><link rel="icon" href="/ignored.png">"#;
        let links: Vec<_> = declared_icons(&page, head).map(|url| url.to_string()).collect();

        assert_eq!(links, ["https://www.example.net/welcome/marks/site.svg?size=64&mode=day"]);
    }

    #[test]
    fn downloads_only_the_site_artwork_and_supports_ico_fallback() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let origin = format!("http://{}", listener.local_addr().unwrap());

        let worker = thread::spawn(move || {

            let image = RgbaImage::from_pixel(32, 16, image::Rgba([228, 51, 66, 255]));
            let mut icon = Vec::new();

            image::codecs::ico::IcoEncoder::new(&mut icon)
                .write_image(image.as_raw(), 32, 16, image::ExtendedColorType::Rgba8)
                .unwrap();

            let mut paths = vec![];

            for _ in 0..3 {

                let (mut socket, _) = listener.accept().unwrap();

                socket.set_read_timeout(Some(Duration::from_secs(4))).unwrap();

                let mut reader = BufReader::new(&socket);
                let mut request = String::new();

                reader.read_line(&mut request).unwrap();

                let path = request.split_ascii_whitespace().nth(1).unwrap();

                paths.push(path.to_owned());

                for line in reader.lines().map_while(Result::ok) {
                    if line.is_empty() {
                        break;
                    }
                }

                if path == "/" {
                    write!(
                        socket,
                        "HTTP/1.1 302 Found\r\nLocation: /welcome\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    )
                    .unwrap();
                } else {

                    let body = if path == "/welcome" { b"<head></head>".as_slice() } else { &icon };

                    write!(
                        socket,
                        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        body.len()
                    )
                    .unwrap();
                    socket.write_all(body).unwrap();

                }

            }

            paths

        });

        let found = lookup(&Context::isolated(), &format!("{origin}/saved?private=123#section"));
        let bytes = STANDARD.decode(found["png"].as_str().expect("favicon")).unwrap();
        let normalized = image::load_from_memory(&bytes).unwrap().into_rgba8();

        assert_eq!(normalized.dimensions(), (64, 64));
        assert_eq!(normalized.get_pixel(32, 32).0, [228, 51, 66, 255]);
        assert_eq!(normalized.get_pixel(32, 4).0[3], 0);
        assert_eq!(worker.join().unwrap(), ["/", "/welcome", "/favicon.ico"]);
    }

    #[test]
    fn rasterizes_svg_with_transparency_and_rejects_unreadable_art() {
        let logo = br#"<svg xmlns="http://www.w3.org/2000/svg" width="256" height="128">
            <circle cx="128" cy="64" r="60" fill="blue"/></svg>"#;
        let icon = icon_image(logo).unwrap();

        assert_eq!(icon.get_pixel(32, 32).0, [0, 0, 255, 255]);
        assert_eq!(icon.get_pixel(0, 0).0[3], 0);

        assert!(icon_image(b"<html>no icon</html>").is_none());
    }
}
