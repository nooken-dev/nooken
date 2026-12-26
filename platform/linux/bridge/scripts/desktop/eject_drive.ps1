function Invoke-NookenDriveEject {
    param([string]$Letter, [string]$Serial)
    $ErrorActionPreference = 'Stop'
    if ($Letter -cnotmatch '^[A-Z]:$' -or $Serial -notmatch '^[0-9a-f]+$') { return 'unavailable' }

    $filter = "DeviceID = '$Letter'"
    $volume = Get-CimInstance Win32_LogicalDisk -Filter $filter
    if (-not $volume -or $volume.VolumeSerialNumber -ne $Serial) { return 'missing' }

    $partition = Get-Partition -DriveLetter $Letter[0] -ErrorAction SilentlyContinue
    if (-not $partition) { return 'unavailable' }
    $disk = Get-Disk -Number $partition.DiskNumber
    $usb = $disk.BusType -eq 'USB'
    if ($disk.IsBoot -or $disk.IsSystem -or (-not $usb -and $volume.DriveType -ne 2)) { return 'unavailable' }

    $instance = (Get-CimInstance Win32_DiskDrive -Filter "Index = $($disk.Number)").PNPDeviceID
    while ($instance) {
        # USB SSDs may start at a SCSI disk node. Look for the removable device
        # before reaching the parent hub or controller.
        if ($usb -and $instance -notmatch '^(USBSTOR\\|SCSI\\|USB\\VID_)') { return 'unavailable' }
        $caps = Get-PnpDeviceProperty -InstanceId $instance -KeyName DEVPKEY_Device_Capabilities
        if ($caps.Data -band 4) { break } # CM_DEVCAP_REMOVABLE
        if (-not $usb -or ($instance -like 'USB\VID_*' -and $instance -notmatch '&MI_[0-9a-f]{2}\\')) {
            return 'unavailable'
        }
        $instance = (Get-PnpDeviceProperty -InstanceId $instance -KeyName DEVPKEY_Device_Parent).Data
    }
    if (-not $instance) { return 'unavailable' }

    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
using System.Text;

public static class NookenDriveRemoval {
    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    public static extern uint CM_Locate_DevNodeW(out uint device, string instance, uint flags);

    [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    public static extern uint CM_Request_Device_EjectW(uint device, out uint veto, StringBuilder name, uint length, uint flags);
}
'@

    # Recheck the letter after resolving the physical device.
    $volume = Get-CimInstance Win32_LogicalDisk -Filter $filter
    if (-not $volume -or $volume.VolumeSerialNumber -ne $Serial) { return 'missing' }
    [uint32]$node = 0
    if ([NookenDriveRemoval]::CM_Locate_DevNodeW([ref]$node, $instance, 0) -ne 0) { return 'missing' }
    [uint32]$veto = 0
    $vetoName = [Text.StringBuilder]::new(260)
    if ([NookenDriveRemoval]::CM_Request_Device_EjectW($node, [ref]$veto, $vetoName, $vetoName.Capacity, 0) -eq 0) {
        return 'ejected'
    }
    return 'failed'
}
