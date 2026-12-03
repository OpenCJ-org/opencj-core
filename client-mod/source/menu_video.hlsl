// Match build_main_menu_video.py: R/G carry cell width/8 and height/8.
// B packs columns - 1 in three low bits and frame count - 1 in five high bits.
// Alpha is a one-based frame selector. Only texture alpha controls displayed coverage.
sampler2D colorMapSampler : register(s0);
float4 main(float2 uv : TEXCOORD0, float4 color : COLOR0) : COLOR
{
    float4 packed = floor(saturate(color) * 255.0 + 0.5);
    float2 cell = packed.rg * 8.0;
    float lastFrame = floor(packed.b / 8.0);
    float columns = packed.b - lastFrame * 8.0 + 1.0;
    // Visibility and alpha read the native clock separately. A page may still
    // draw after its selector advances; hold its endpoint instead of empty cells.
    float slot = clamp(packed.a - 1.0, 0.0, lastFrame);
    float row = floor(slot / columns);
    float column = slot - row * columns;
    // UVs cover texel edges: native-size quads sample native texel centers.
    float2 atlasUV = (float2(column, row) * cell + 4.0 + saturate(uv) * (cell - 8.0)) / 2048.0;
    return tex2D(colorMapSampler, atlasUV);
}
