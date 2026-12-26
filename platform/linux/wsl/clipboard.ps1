$ErrorActionPreference = 'Stop'

# Windows PowerShell runs this on an STA thread. Requests and replies each
# start with three little-endian uint32s (operation or format, sequence, size).
# Only explicit requests touch the clipboard. Payloads stay in the pipe.
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

public static class NookenClipboard
{
    const uint Text = 1, Png = 2, Sequence = 3, Read = 4, Unavailable = 5, TooLarge = 6;
    const int MaxText = 1024 * 1024, MaxPng = 64 * 1024 * 1024;

    [DllImport("user32.dll")]
    static extern uint GetClipboardSequenceNumber();

    static void Reply(BinaryWriter output, uint kind, byte[] bytes = null)
    {
        output.Write(kind);
        output.Write(GetClipboardSequenceNumber());
        output.Write(bytes == null ? 0 : bytes.Length);
        if (bytes != null) output.Write(bytes);
        output.Flush();
    }

    static bool Fits(Image image)
    {
        return image.Width <= 10000 && image.Height <= 5760
            && (long)image.Width * image.Height <= 24000000;
    }

    static void Paste(BinaryWriter output, uint skip)
    {
        if (skip != 0 && GetClipboardSequenceNumber() == skip)
        {
            Reply(output, 0);
            return;
        }
        IDataObject data = Clipboard.GetDataObject();
        if (data != null)
        {
            // A registered PNG preserves alpha. Snipping Tool also publishes
            // standard bitmaps, which WinForms obtains through CF_BITMAP.
            using (MemoryStream png = data.GetData("PNG", false) as MemoryStream)
            {
                if (png != null && png.Length > 0)
                {
                    if (png.Length > MaxPng) Reply(output, TooLarge);
                    else Reply(output, Png, png.ToArray());
                    return;
                }
            }
            using (Image bitmap = data.GetData(DataFormats.Bitmap, true) as Image)
            {
                if (bitmap != null)
                {
                    if (!Fits(bitmap))
                    {
                        Reply(output, TooLarge);
                        return;
                    }
                    using (MemoryStream png = new MemoryStream())
                    {
                        bitmap.Save(png, ImageFormat.Png);
                        if (png.Length > MaxPng) Reply(output, TooLarge);
                        else Reply(output, Png, png.ToArray());
                    }
                    return;
                }
            }
            // Explorer copies remain file lists even if another provider
            // supplies a string rendering of the same selection.
            if (!data.GetDataPresent(DataFormats.FileDrop, false))
            {
                string text = data.GetData(DataFormats.UnicodeText, true) as string;
                if (!String.IsNullOrEmpty(text))
                {
                    if (Encoding.UTF8.GetByteCount(text) > MaxText) Reply(output, TooLarge);
                    else Reply(output, Text, Encoding.UTF8.GetBytes(text));
                    return;
                }
            }
        }
        Reply(output, 0);
    }

    static void Copy(BinaryWriter output, uint format, uint expected, byte[] bytes)
    {
        DataObject data = new DataObject();
        if (format == Text)
        {
            data.SetText(Encoding.UTF8.GetString(bytes), TextDataFormat.UnicodeText);
            Publish(output, expected, data);
            return;
        }
        using (MemoryStream png = new MemoryStream(bytes, false))
        using (Image bitmap = Image.FromStream(png))
        {
            if (!Fits(bitmap))
            {
                Reply(output, TooLarge);
                return;
            }
            png.Position = 0;
            data.SetData("PNG", false, png);
            data.SetImage(bitmap);
            Publish(output, expected, data);
        }
    }

    static void Publish(BinaryWriter output, uint expected, DataObject data)
    {
        // A Windows copy during a slow app transfer takes precedence.
        if (GetClipboardSequenceNumber() == expected)
        {
            Clipboard.SetDataObject(data, true, 1, 0);
            Reply(output, Sequence);
        }
        else Reply(output, 0);
    }

    public static void Serve()
    {
        using (BinaryReader input = new BinaryReader(Console.OpenStandardInput()))
        using (BinaryWriter output = new BinaryWriter(Console.OpenStandardOutput()))
        {
            while (true)
            {
                uint operation;
                try { operation = input.ReadUInt32(); }
                catch (EndOfStreamException) { return; }
                uint sequence = input.ReadUInt32();
                int size = input.ReadInt32();
                int limit = operation == Text ? MaxText : operation == Png ? MaxPng : 0;
                if (size < 0 || size > limit) return;
                byte[] bytes = input.ReadBytes(size);
                if (bytes.Length != size) return;
                try
                {
                    if (operation == Read) Paste(output, sequence);
                    else if (operation == Sequence) Reply(output, 0);
                    else if (size > 0) Copy(output, operation, sequence, bytes);
                    else return;
                }
                catch (ExternalException) { Reply(output, Unavailable); }
                catch (ArgumentException) { Reply(output, Unavailable); }
            }
        }
    }
}
'@

[NookenClipboard]::Serve()
