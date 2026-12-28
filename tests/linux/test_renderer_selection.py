"""Verify the Linux launcher's probe against synthetic DRM devices."""

from pathlib import Path
import subprocess
import tempfile
import unittest


ENGINE = Path(__file__).resolve().parents[2] / "scripts/launch/wayland-engine.sh"
SOFTWARE = "01000" + "0" * 59


class RendererSelection(unittest.TestCase):
    def setUp(self):
        self.drm = Path(self.enterContext(tempfile.TemporaryDirectory()))

    def add_device(self, index, driver="virtio_gpu", features=SOFTWARE, pci_child=False):
        device = self.drm / f"renderD{index}" / "device"
        if pci_child:
            device.mkdir(parents=True)
            (device / "driver").symlink_to("/sys/bus/pci/drivers/virtio-pci")
            device /= "virtio0"
        device.mkdir(parents=True)
        (device / "driver").symlink_to(f"/sys/bus/virtio/drivers/{driver}")
        if features is not None:
            (device / "features").write_text(features + "\n")

    def software_virtio_only(self):
        result = subprocess.run(
            ["bash", "-c", 'source "$1"; nooken_software_virtio_only "$2"',
             "bash", str(ENGINE), str(self.drm)],
            check=False,
        )
        return result.returncode == 0

    def test_software_devices_under_both_sysfs_layouts(self):
        self.add_device(128)
        self.add_device(129, pci_child=True)
        self.assertTrue(self.software_virtio_only())

    def test_keeps_vulkan_when_a_hardware_device_is_present(self):
        self.add_device(128, pci_child=True)
        self.add_device(129, driver="amdgpu")
        self.assertFalse(self.software_virtio_only())

    def test_keeps_vulkan_for_accelerated_virtio_devices(self):
        self.add_device(128)
        capabilities = self.drm / "renderD128/device/features"
        for bit in (0, 4):
            with self.subTest(bit=bit):
                capabilities.write_text(SOFTWARE[:bit] + "1" + SOFTWARE[bit + 1:] + "\n")
                self.assertFalse(self.software_virtio_only())

    def test_keeps_vulkan_when_capabilities_are_unknown(self):
        self.assertFalse(self.software_virtio_only())
        self.add_device(128, features=None)
        self.assertFalse(self.software_virtio_only())
