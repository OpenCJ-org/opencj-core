// OpenCJ map preview sheet: the item colour's alpha carries the cell number, counted from 1.
// A 4096x2048 sheet holds 6 x 5 cells of 656x360 pixels, each inside an 8-pixel border of
// repeated edge pixels (source/build_map_previews.py). Previews are drawn opaque.
sampler2D colorMapSampler : register(s0);
float4 main(float2 uv : TEXCOORD0, float4 color : COLOR0) : COLOR
{
    float cell = floor(saturate(color.a) * 255.0 + 0.5) - 1.0;
    cell = clamp(cell, 0.0, 29.0);
    // Half a cell of margin keeps a reciprocal-based division from rounding 6/6 down to 0.
    float row = floor((cell + 0.5) / 6.0);
    float column = cell - row * 6.0;
    float2 sheetPixel = float2(column * 672.0, row * 376.0) + 8.0
        + saturate(uv) * float2(656.0, 360.0);
    return float4(tex2D(colorMapSampler, sheetPixel / float2(4096.0, 2048.0)).rgb, 1.0);
}
