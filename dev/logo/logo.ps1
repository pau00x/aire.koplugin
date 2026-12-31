param([string]$Src, [string]$OutDir)
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class LogoTool {
    static double Lum(byte r, byte g, byte b) { return 0.299 * r + 0.587 * g + 0.114 * b; }
    // Recorta a la palabra (con margen pad) y devuelve PNG transparente con el color dado;
    // la opacidad sale de lo oscuro que era cada píxel (conserva el suavizado).
    public static void Make(string src, string dst, int cr, int cg, int cb, double padFrac) {
        using (var bmp = new Bitmap(src)) {
            int W = bmp.Width, H = bmp.Height;
            var rect = new Rectangle(0, 0, W, H);
            var data = bmp.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            int stride = data.Stride;
            byte[] px = new byte[stride * H];
            Marshal.Copy(data.Scan0, px, 0, px.Length);
            bmp.UnlockBits(data);
            // Fondo: mediana aproximada de las esquinas; texto: lo más oscuro
            double bg = 0; int n = 0;
            for (int y = 0; y < 20; y++) for (int x = 0; x < 20; x++) {
                int i = y * stride + x * 3; bg += Lum(px[i + 2], px[i + 1], px[i]); n++;
            }
            bg /= n;
            double ink = 255;
            for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
                int i = y * stride + x * 3; double l = Lum(px[i + 2], px[i + 1], px[i]);
                if (l < ink) ink = l;
            }
            // Caja de la palabra: píxeles claramente más oscuros que el fondo
            double thr = bg - (bg - ink) * 0.35;
            int x0 = W, y0 = H, x1 = -1, y1 = -1;
            for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
                int i = y * stride + x * 3;
                if (Lum(px[i + 2], px[i + 1], px[i]) < thr) {
                    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
                }
            }
            int pad = (int)Math.Round((y1 - y0) * padFrac);
            x0 = Math.Max(0, x0 - pad); y0 = Math.Max(0, y0 - pad);
            x1 = Math.Min(W - 1, x1 + pad); y1 = Math.Min(H - 1, y1 + pad);
            int ow = x1 - x0 + 1, oh = y1 - y0 + 1;
            using (var outb = new Bitmap(ow, oh, PixelFormat.Format32bppArgb)) {
                var od = outb.LockBits(new Rectangle(0, 0, ow, oh), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
                byte[] o = new byte[od.Stride * oh];
                for (int y = 0; y < oh; y++) for (int x = 0; x < ow; x++) {
                    int i = (y + y0) * stride + (x + x0) * 3;
                    double l = Lum(px[i + 2], px[i + 1], px[i]);
                    // Margen bajo el fondo para que el ruido del JPG quede transparente
                    double a = (bg - 6 - l) / (bg - 6 - ink - 4);
                    if (a < 0) a = 0; if (a > 1) a = 1;
                    int j = y * od.Stride + x * 4;
                    o[j] = (byte)cb; o[j + 1] = (byte)cg; o[j + 2] = (byte)cr; o[j + 3] = (byte)Math.Round(a * 255);
                }
                Marshal.Copy(o, 0, od.Scan0, o.Length);
                outb.UnlockBits(od);
                outb.Save(dst, ImageFormat.Png);
            }
            Console.WriteLine(dst + " " + ow + "x" + oh + " (fondo " + Math.Round(bg) + ", tinta " + Math.Round(ink) + ")");
        }
    }
}
'@
# Margen alrededor de la palabra: 12 % de su alto
[LogoTool]::Make($Src, (Join-Path $OutDir "aire-logo.png"), 0x38, 0x35, 0x31, 0.12)
[LogoTool]::Make($Src, (Join-Path $OutDir "aire-logo-dark.png"), 0xE8, 0xE6, 0xE3, 0.12)
