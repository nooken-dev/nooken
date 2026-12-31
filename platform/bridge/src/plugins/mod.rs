//! Review pins for first-party executable ZIPs. Neither the catalog, manifest,
//! nor an archive-supplied checksum can confer permission to run native code.
//! Use b3sum on the exact release and its layout.json. Keep old layout pins
//! when retiring code so that disabled and removed locations remain readable.
pub(crate) struct Release {
    pub archive: &'static str,
    pub layout: &'static str,
}

pub(crate) const RELEASES: &[Release] = &[Release {
    archive: "3adff676025b08d89e0ee2686b8c196e47fe6c33e03e7a8f41ee385047a41546",
    layout: "5850ddb818342c1a4f3ebd3907a033c186f9e6d4daad5d0aeac1d1543371a100",
}];

pub(crate) fn trusted_archive(data: &[u8]) -> bool {
    let digest = blake3::hash(data).to_hex();

    RELEASES.iter().any(|release| release.archive == digest.as_str())
}
