use super::*;

use std::{
    fs,
    os::unix::fs::{PermissionsExt, symlink},
};

const ELF_FIXTURE: &[u8] = b"\x7fELF\x02\x01\x01\0\0\0\0\0\0\0\0\0\x02\0\x3e\0\0\0\0\0";

const FIXTURE: Release = Release {
    package_sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    asset_sha256: "79d53f4e21036cba6efed53918b6b066737c477a0321c42d524ebfbd869ed665",
    asset_size: ELF_FIXTURE.len(),
    ..SNAPMAKER
};

#[test]
fn same_plugin_identity_cannot_authorize_a_repacked_zip() {
    assert_eq!(
        Release::authorized(
            SNAPMAKER.companion_id,
            "milewski.nooken-snapmaker-u1-plugin",
            SNAPMAKER.package_sha256
        ),
        Ok(SNAPMAKER)
    );

    assert!(
        Release::authorized(
            SNAPMAKER.companion_id,
            "milewski.nooken-snapmaker-u1-plugin",
            FIXTURE.package_sha256
        )
        .is_err()
    );
    assert!(
        Release::authorized(
            SNAPMAKER.companion_id,
            "someone-else.nooken-snapmaker-u1-plugin",
            SNAPMAKER.package_sha256
        )
        .is_err()
    );
}

#[test]
fn redirect_stays_on_github_release_assets_over_https() {
    let origin = Url::parse(FIXTURE.asset_url).unwrap();
    let allowed = "https://release-assets.githubusercontent.com/example?signature=state";
    let asset = redirect(&origin, allowed).unwrap();

    assert_eq!(asset.as_str(), allowed);
    assert_eq!(redirect(&asset, "/next").unwrap().path(), "/next");

    for invalid in [
        "http://release-assets.githubusercontent.com/example",
        "https://release-assets.githubusercontent.com.attacker.invalid/example",
        "https://release-assets.githubusercontent.com:8443/example",
        "https://user@release-assets.githubusercontent.com/example",
        "https://127.0.0.1/example",
        "file:///etc/passwd",
    ] {
        assert!(redirect(&origin, invalid).is_none(), "{invalid}");
    }
}

#[test]
fn download_bytes_must_match_size_header_and_digest() {
    let context = Context::isolated();
    let verified = FIXTURE.read_download(&context, ELF_FIXTURE).unwrap();

    assert_eq!(verified.0, ELF_FIXTURE);

    assert!(FIXTURE.read_download(&context, &ELF_FIXTURE[..ELF_FIXTURE.len() - 1]).is_err());
    assert!(
        FIXTURE
            .read_download(&context, [ELF_FIXTURE, b"extra"].concat().as_slice())
            .is_err()
    );

    let mut modified = ELF_FIXTURE.to_vec();

    modified[ELF_FIXTURE.len() - 1] = 1;

    assert!(FIXTURE.read_download(&context, modified.as_slice()).is_err());
}

#[test]
fn cache_is_private_by_profile_and_reviewed_release_and_reverified_on_open() {
    let profile = tempfile::tempdir().unwrap();
    let other = tempfile::tempdir().unwrap();

    let another_package = Release {
        package_sha256: SNAPMAKER.package_sha256,
        ..FIXTURE
    };

    assert!(!Install::staged(profile.path(), FIXTURE).unwrap());

    let install = Install::open(profile.path(), FIXTURE, true).unwrap().unwrap();

    install.store(&FIXTURE.verify(ELF_FIXTURE.to_vec()).unwrap()).unwrap();

    assert!(Install::staged(profile.path(), FIXTURE).unwrap());
    assert!(!Install::staged(profile.path(), another_package).unwrap());
    assert!(!Install::staged(other.path(), FIXTURE).unwrap());

    let data = install.data_dir().unwrap();

    assert_eq!(fs::metadata(&data).unwrap().permissions().mode() & 0o777, 0o700);
    assert_eq!(
        Install::open(profile.path(), another_package, true)
            .unwrap()
            .unwrap()
            .data_dir()
            .unwrap(),
        data
    );

    let cached = install
        .companion_path
        .join("packages")
        .join(FIXTURE.package_sha256)
        .join(FIXTURE.asset_sha256)
        .join(EXECUTABLE);

    assert_eq!(fs::metadata(&cached).unwrap().permissions().mode() & 0o777, 0o600);

    fs::write(cached, vec![b'x'; ELF_FIXTURE.len()]).unwrap();

    assert!(install.cached(FIXTURE).unwrap().is_none());
}

#[test]
fn directory_and_executable_symlinks_are_rejected() {
    let profile = tempfile::tempdir().unwrap();
    let outside = tempfile::tempdir().unwrap();
    let redirected = profile.path().join(STORE);

    symlink(outside.path(), &redirected).unwrap();

    assert!(Install::open(profile.path(), FIXTURE, true).is_err());

    assert_eq!(outside.path().read_dir().unwrap().count(), 0);

    fs::remove_file(redirected).unwrap();

    let install = Install::open(profile.path(), FIXTURE, true).unwrap().unwrap();
    let outside_file = outside.path().join("fixture");

    fs::write(&outside_file, ELF_FIXTURE).unwrap();

    let cached = install
        .companion_path
        .join("packages")
        .join(FIXTURE.package_sha256)
        .join(FIXTURE.asset_sha256)
        .join(EXECUTABLE);

    symlink(&outside_file, cached).unwrap();

    assert!(install.cached(FIXTURE).is_err());
}

#[test]
fn validated_bytes_are_sealed_before_exec() {
    let file = FIXTURE.verify(ELF_FIXTURE.to_vec()).unwrap().seal().unwrap();

    assert!(
        rustix::fs::fcntl_get_seals(&file)
            .unwrap()
            .contains(SealFlags::SEAL | SealFlags::SHRINK | SealFlags::GROW | SealFlags::WRITE)
    );
    assert!((&file).write_all(b"tamper").is_err());
}

#[test]
fn sealed_executable_can_start_with_the_managed_command() {
    use std::fmt::Write as _;

    // A no-op local executable exercises the kernel handoff without a device or network service.
    let bytes = fs::read("/bin/true").unwrap();

    let sha256 = digest(&SHA256, &bytes).as_ref().iter().fold(String::new(), |mut hex, byte| {

        write!(hex, "{byte:02x}").unwrap();
        hex

    });

    let release = Release {
        asset_sha256: Box::leak(sha256.into_boxed_str()),
        asset_size: bytes.len(),
        ..FIXTURE
    };

    let file = release.verify(bytes).unwrap().seal().unwrap();
    let data = tempfile::tempdir().unwrap();

    assert!(super::super::command(&file, data.path()).status().unwrap().success());
}
