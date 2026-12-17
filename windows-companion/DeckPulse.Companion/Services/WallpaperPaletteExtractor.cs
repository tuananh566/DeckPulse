using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace DeckPulse.Companion.Services;

public readonly record struct WallpaperPalette(string SurfaceHex, string TileHex, string AccentHex);

public static class WallpaperPaletteExtractor
{
    public static WallpaperPalette? ExtractFromFile(string? filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath) || !File.Exists(filePath))
            return null;

        try
        {
            using var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var decoder = BitmapDecoder.Create(fs, BitmapCreateOptions.IgnoreColorProfile, BitmapCacheOption.OnLoad);
            if (decoder.Frames.Count == 0)
                return null;

            BitmapSource frame = decoder.Frames[0];
            double scale = Math.Min(64.0 / Math.Max(1, frame.PixelWidth), 64.0 / Math.Max(1, frame.PixelHeight));
            if (scale < 1.0)
            {
                frame = new TransformedBitmap(frame, new ScaleTransform(scale, scale));
            }

            if (frame.Format != PixelFormats.Bgra32)
            {
                frame = new FormatConvertedBitmap(frame, PixelFormats.Bgra32, null, 0);
            }

            int width = frame.PixelWidth;
            int height = frame.PixelHeight;
            if (width <= 0 || height <= 0)
                return null;

            int stride = width * 4;
            byte[] pixels = new byte[height * stride];
            frame.CopyPixels(pixels, stride, 0);

            const int binCount = 24; // 15-degree hue bins
            var binScore = new double[binCount];
            var binR = new double[binCount];
            var binG = new double[binCount];
            var binB = new double[binCount];
            var binWeight = new double[binCount];

            double ambR = 0, ambG = 0, ambB = 0, ambWeight = 0;

            for (int i = 0; i < pixels.Length; i += 4)
            {
                byte b = pixels[i];
                byte g = pixels[i + 1];
                byte r = pixels[i + 2];
                byte a = pixels[i + 3];
                if (a < 64) continue;

                RgbToHsl(r, g, b, out double h, out double s, out double l);

                // Ambient tint: skip near-pure black and near-pure white extremes
                if (l > 0.05 && l < 0.94)
                {
                    double w = 0.35 + s * 0.65;
                    ambR += r * w;
                    ambG += g * w;
                    ambB += b * w;
                    ambWeight += w;
                }

                // Accent bin: favor saturated mid-bright pixels
                if (s > 0.14 && l > 0.14 && l < 0.90)
                {
                    int bin = Math.Clamp((int)(h / 15.0) % binCount, 0, binCount - 1);
                    double lightnessWeight = 1.0 - Math.Abs(l - 0.55) * 1.1;
                    lightnessWeight = Math.Max(0.20, lightnessWeight);
                    double score = (0.25 + Math.Pow(s, 1.6)) * lightnessWeight;

                    binScore[bin] += score;
                    binR[bin] += r * score;
                    binG[bin] += g * score;
                    binB[bin] += b * score;
                    binWeight[bin] += score;
                }
            }

            // Build Surface & Tile hexes from ambient color
            double surfH = 220, surfS = 0.32, surfL = 0.11;
            if (ambWeight > 0.01)
            {
                byte ar = (byte)Math.Clamp(Math.Round(ambR / ambWeight), 0, 255);
                byte ag = (byte)Math.Clamp(Math.Round(ambG / ambWeight), 0, 255);
                byte ab = (byte)Math.Clamp(Math.Round(ambB / ambWeight), 0, 255);
                RgbToHsl(ar, ag, ab, out surfH, out double rawS, out double rawL);

                bool isMonochrome = rawS < 0.09;
                surfS = isMonochrome ? 0.06 : Math.Clamp(rawS * 0.55, 0.14, 0.42);
                surfL = Math.Clamp(rawL * 0.30, 0.08, 0.13);
            }

            var (sr, sg, sb) = HslToRgb(surfH, surfS, surfL);
            string surfaceHex = $"#{sr:X2}{sg:X2}{sb:X2}";

            bool tileMono = surfS <= 0.07;
            double tileS = tileMono ? 0.08 : Math.Clamp(surfS * 1.18, 0.18, 0.50);
            double tileL = Math.Clamp(surfL + 0.075, 0.15, 0.22);
            var (tr, tg, tb) = HslToRgb(surfH, tileS, tileL);
            string tileHex = $"#{tr:X2}{tg:X2}{tb:X2}";

            // Build vibrant Accent hex from winning hue bin
            int bestBin = -1;
            double bestVal = 0;
            for (int b = 0; b < binCount; b++)
            {
                if (binScore[b] > bestVal)
                {
                    bestVal = binScore[b];
                    bestBin = b;
                }
            }

            string accentHex;
            double minThreshold = Math.Max(2.0, (width * height) * 0.008);
            if (bestBin >= 0 && binWeight[bestBin] > minThreshold)
            {
                byte wr = (byte)Math.Clamp(Math.Round(binR[bestBin] / binWeight[bestBin]), 0, 255);
                byte wg = (byte)Math.Clamp(Math.Round(binG[bestBin] / binWeight[bestBin]), 0, 255);
                byte wb = (byte)Math.Clamp(Math.Round(binB[bestBin] / binWeight[bestBin]), 0, 255);
                RgbToHsl(wr, wg, wb, out double ah, out double asat, out double al);

                double normS = Math.Clamp(asat, 0.58, 0.85);
                double normL = Math.Clamp(al, 0.60, 0.72);
                var (acr, acg, acb) = HslToRgb(ah, normS, normL);
                accentHex = $"#{acr:X2}{acg:X2}{acb:X2}";
            }
            else
            {
                // Monochrome fallback: crisp cool-silver or warm-ivory accent
                var (acr, acg, acb) = HslToRgb(surfH, 0.08, 0.82);
                accentHex = $"#{acr:X2}{acg:X2}{acb:X2}";
            }

            return new WallpaperPalette(surfaceHex, tileHex, accentHex);
        }
        catch
        {
            return null;
        }
    }

    private static void RgbToHsl(byte rByte, byte gByte, byte bByte, out double h, out double s, out double l)
    {
        double r = rByte / 255.0;
        double g = gByte / 255.0;
        double b = bByte / 255.0;

        double max = Math.Max(r, Math.Max(g, b));
        double min = Math.Min(r, Math.Min(g, b));
        l = (max + min) / 2.0;

        double d = max - min;
        if (d < 1e-6)
        {
            h = 0;
            s = 0;
            return;
        }

        s = l > 0.5 ? d / (2.0 - max - min) : d / (max + min);

        if (max == r)
            h = (g - b) / d + (g < b ? 6.0 : 0.0);
        else if (max == g)
            h = (b - r) / d + 2.0;
        else
            h = (r - g) / d + 4.0;

        h *= 60.0;
    }

    private static (byte r, byte g, byte b) HslToRgb(double h, double s, double l)
    {
        h = ((h % 360.0) + 360.0) % 360.0;
        s = Math.Clamp(s, 0.0, 1.0);
        l = Math.Clamp(l, 0.0, 1.0);

        if (s < 1e-6)
        {
            byte gray = (byte)Math.Clamp(Math.Round(l * 255.0), 0, 255);
            return (gray, gray, gray);
        }

        double q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
        double p = 2.0 * l - q;
        double hk = h / 360.0;

        double r = HueToChannel(p, q, hk + 1.0 / 3.0);
        double g = HueToChannel(p, q, hk);
        double b = HueToChannel(p, q, hk - 1.0 / 3.0);

        return (
            (byte)Math.Clamp(Math.Round(r * 255.0), 0, 255),
            (byte)Math.Clamp(Math.Round(g * 255.0), 0, 255),
            (byte)Math.Clamp(Math.Round(b * 255.0), 0, 255)
        );
    }

    private static double HueToChannel(double p, double q, double t)
    {
        if (t < 0) t += 1.0;
        if (t > 1) t -= 1.0;
        if (t < 1.0 / 6.0) return p + (q - p) * 6.0 * t;
        if (t < 1.0 / 2.0) return q;
        if (t < 2.0 / 3.0) return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
        return p;
    }
}
