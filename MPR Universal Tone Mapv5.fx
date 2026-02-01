/*
 * ===========================================================================================
 * MPR UNIVERSAL TONE MAP (Final Master)
 * Copyright (c) 2026 Must Play Reviews
 * * CREATED: 2026-01-01
 * * UPDATED: 2026-01-29 (v5.0: Added Luminance Sharpness & Vibrance)
 * * LICENSE: MIT License
 * ===========================================================================================
 */

#include "ReShade.fxh"

// ------------------------------------------------------------------------------------------------
// 1. UI: THE PIPELINE
// ------------------------------------------------------------------------------------------------

uniform int iSignalMode <
    ui_category = "0. Calibration & Debug";
    ui_type = "combo";
    ui_label = "Signal Source";
    ui_tooltip = "Selects the input signal.\n\n"
                 "GAME INPUT: Normal gameplay.\n"
                 "PLUGE PATTERN: Internal test pattern to calibrate black levels.";
    ui_items = "Game Input (Default)\0Internal PLUGE Pattern (Calibration)\0";
> = 0;

uniform int iSafetyMode <
    ui_category = "0. Calibration & Debug";
    ui_type = "combo";
    ui_label = "Peak Limit (Safety Guardrail)";
    ui_tooltip = "Sets the 'Ceiling' for the Debug Test.\n"
                 "Use this to check if your contrast is ruining the image.\n\n"
                 "STANDARD (Default): Warns/Clips at 1.0 (100%). Best for SDR safety.\n"
                 "OLED SAFETY: Warns/Clips at 0.90 (90%). Leaves a 10% buffer for ABL.\n"
                 "UNCAPPED: No limit. Essential for HDR/Inverse Tone Mapping.";
    ui_items = "Standard (Clip at 1.0 / 100%)\0OLED Safety (Buffer at 90% / 10% Cutoff)\0Uncapped (No Limit)\0";
> = 0;

uniform bool bShowClipping < 
    ui_category = "0. Calibration & Debug";
    ui_label = "DEBUG: Contrast Test"; 
    ui_tooltip = "TEST YOUR SETTINGS.\n"
                 "If you see colors, your contrast/density is too high.\n\n"
                 "MAGENTA = Warning Zone (Near Limit).\n"
                 "RED = Image Ruined (Information Lost).";
> = false;

uniform bool bMasterBypass < 
    ui_category = "0. Calibration & Debug";
    ui_label = "MASTER BYPASS";
    ui_tooltip = "Instantly disables all processing for A/B comparison.";
> = false;

// ------------------------------------------------------------------------------------------------
// STAGE 1: INPUT EXPOSURE
// ------------------------------------------------------------------------------------------------

uniform bool bEnablePreRepair < 
    ui_category = "1. Pipeline Stage 1: De-Light";
    ui_label = "Enable Input Normalization";
    ui_tooltip = "If ON, applies the 'Input Balance' slider below to normalize the game signal before tone mapping."; 
> = true;

uniform float fInputBalance < 
    ui_category = "1. Pipeline Stage 1: De-Light";
    ui_type = "slider"; 
    ui_label = "Target Input Nits"; 
    ui_tooltip = "STEP 1: NORMALIZE THE IMAGE.\n"
                 "Think of this as ISO or Sensitivity.\n\n"
                 "LOWER (<100): Boosts brightness. Use for dark/dim games.\n"
                 "HIGHER (>100): Lowers sensitivity. Use for blown-out games.\n"
                 "DEFAULT: 100 (Neutral).";
    ui_step = 1.0; ui_min = 1.0; ui_max = 500.0;
> = 100.0;

// ------------------------------------------------------------------------------------------------
// STAGE 2: RE-LIGHT (COMPRESSION & APERTURE)
// ------------------------------------------------------------------------------------------------

uniform bool bBypassToneMap < 
    ui_category = "2. Pipeline Stage 2: Re-Light";
    ui_label = "Bypass Tone Map (Gamma Only)";
    ui_tooltip = "Disables the physics-based compression curve.\n\n"
                 "OFF (Default): Applies MPR Physics (Sqrt) compression.\n"
                 "ON: Pure Gamma/Contrast mode (Linear throughput).";
> = false;

uniform float fAperture < 
    ui_category = "2. Pipeline Stage 2: Re-Light";
    ui_type = "slider";
    ui_label = "Luma Aperture (Highlight Tamer)"; 
    ui_tooltip = "STEP 2: CONTROL LIGHT INTAKE (F-STOP).\n"
                 "Controls how much light enters the tone mapper.\n\n"
                 "HIGHER VALUES: 'Closes' the aperture. Darkens the image to reveal sky/cloud details.\n"
                 "LOWER VALUES: 'Opens' the aperture. Brightens the image.\n"
                 "Use this to fix clipped skies.";
    ui_step = 1.0; ui_min = 0; ui_max = 1000.0;
> = 100.0;

// ------------------------------------------------------------------------------------------------
// STAGE 2a: CONTRAST (DENSITY)
// ------------------------------------------------------------------------------------------------

uniform int iContrastMode <
    ui_category = "2a. Micro-Contrast System";
    ui_type = "combo";
    ui_label = "Micro-Contrast Logic";
    ui_tooltip = "Selects the algorithm used to apply density.\n\n"
                 "WARNING: Sigmoid will INVERT colors if brightness > 1.0 (HDR).\n"
                 "Use Pivot Stacks for HDR/Inverse Tone Mapping.\n\n"
                 "SIGMOID: Smooth S-Curve (SDR Only).\n"
                 "TRIPLE STACK: 3-point contrast. Legacy/Classic look.\n"
                 "QUAD STACK: 4-point contrast. Best for preserving highlight roll-off.";
    ui_items = "Off (Pure Physics)\0Continuous Sigmoid (SDR ONLY - Will Invert > 1.0)\0Triple Pivot Stack (Legacy)\0Quad Pivot Stack (Highlight Preserve)\0";
> = 3; 

uniform float fTargetDensity <
    ui_category = "2a. Micro-Contrast System";
    ui_type = "slider";
    ui_label = "Target Filmic Density";
    ui_tooltip = "STEP 3: SET THE IMAGE 'THICKNESS'.\n"
                 "Controls the depth of the contrast curve.\n\n"
                 "1.43 = Natural (Pi Ratio - Open shadows)\n"
                 "1.50 = Filmic (Cinema Standard - Balanced)\n"
                 "1.73 = Deep (Root 3 - Heavy contrast)\n"
                 "1.77 = Dense (Root Pi - Crushed)";
    ui_min = 1.00; ui_max = 3.00; ui_step = 0.01;
> = 1.50; 

uniform float fHighlightDensity <
    ui_category = "2a. Micro-Contrast System";
    ui_type = "slider";
    ui_label = "Highlight Density";
    ui_tooltip = "Controls the roll-off at the very top of the signal.\n"
                 "Increase this if bright highlights look flat or grey.\n\n"
                 "0.00 = Sharp/Hard Highlights.\n"
                 "1.00 = Soft/Filmic Roll-off.";
    ui_min = 0.00; ui_max = 1.00; ui_step = 0.01;
> = 0.50; 

// ------------------------------------------------------------------------------------------------
// STAGE 3: OUTPUT MASTERING (SHARPNESS & VIBRANCE)
// ------------------------------------------------------------------------------------------------

uniform float fPaperWhite < 
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "SDR Paper White / HDR Peak"; 
    ui_tooltip = "STEP 4: FINAL GAIN.\n"
                 "SDR MODE: Controls the overall brightness of the image (Paper White).\n"
                 "HDR MODE: Sets the peak nits to match your display.";
    ui_min = 10.0; ui_max = 203.0; 
> = 80.0;

uniform float fBlackFloor <
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "Black Floor";
    ui_tooltip = "Lifts the absolute black point.\n"
                 "Use this if your monitor crushes near-black details or for a 'faded film' look.";
    ui_step = 0.001; ui_min = 0.0; ui_max = 0.1;
> = 0.0;

uniform int ColorSpaceMode <
    ui_category = "3. Output Mastering";
    ui_type = "combo";
    ui_label = "Output Color Gamut";
    ui_tooltip = "Transforms the color primaries for specific displays.\n"
                 "NOTE: Standard mode passes the input signal (Rec.709) untouched.\n\n"
                 "sRGB / Rec.709: Standard (Passthrough).\n"
                 "DCI-P3: Expands Rec.709 to P3 (Wide Gamut).\n"
                 "Rec.2020: Expands Rec.709 to Rec.2020 (HDR Standard).";
    ui_items = "sRGB / Rec.709 (Standard)\0DCI-P3 (Wide Gamut Fix)\0Rec.2020 (UHD Standard)\0";
> = 0;

// --- SHARPNESS & VIBRANCE CONTROLS ---

uniform bool bEnableSharpness <
    ui_category = "3. Output Mastering";
    ui_label = "Enable Luminance Sharpness";
> = false;

uniform float fSharpnessInt <
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "Sharpness Intensity";
    ui_min = 0.0; ui_max = 3.0; ui_step = 0.01;
> = 1.0;

uniform float fSharpnessMid <
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "Sharpness Midpoint";
    ui_tooltip = "Luminance value where sharpening is strongest (0.5 = Mid-Grey).";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
> = 0.5;

uniform bool bEnableVibrance <
    ui_category = "3. Output Mastering";
    ui_label = "Enable Luminance Vibrance";
> = false;

uniform float fVibranceInt <
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "Vibrance Intensity";
    ui_tooltip = "Boosts dull colors without clipping already saturated ones.";
    ui_min = 0.0; ui_max = 2.0; ui_step = 0.01;
> = 0.50;

uniform float fVibranceMid <
    ui_category = "3. Output Mastering";
    ui_type = "slider";
    ui_label = "Vibrance Midpoint";
    ui_tooltip = "Luminance value where vibrance is strongest (0.22 = Standard Mid-tones).";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
> = 0.22;

// ------------------------------------------------------------------------------------------------
// STAGE 4: GAMMA & CALIBRATION
// ------------------------------------------------------------------------------------------------

uniform int iMonitorGamma <
    ui_category = "4. SDR Tone Map Selection";
    ui_type = "combo";
    ui_label = "YOUR PHYSICAL MONITOR";
    ui_tooltip = "Select the Gamma setting that your PHYSICAL monitor is set to.\n"
                 "This ensures the shader calculates the correct compensation.\n\n"
                 "Most PC monitors are 2.2.\n"
                 "OLED TVs are usually 2.4.";
    ui_items = "Gamma 2.2 (Standard PC / LCD)\0Gamma 2.4 (OLED / Reference)\0sRGB (Web Standard)\0Gamma 2.6 (Cinema Projector)\0";
> = 0;

uniform int CalibrationMode <
    ui_category = "4. SDR Tone Map Selection";
    ui_type = "combo";
    ui_label = "TARGET LOOK (Tone Map / EOTF)";
    ui_tooltip = "Selects the desired final look or EOTF curve.\n\n"
                 "LINEAR: No gamma applied (Raw engine look).\n"
                 "TARGET GAMMA 2.2/2.4: Standard power laws.\n"
                 "BT.1886: The gold standard for SDR video (Shadow detail + Contrast).\n"
                 "MPR FILM DENSITY: A custom, deep-contrast look inspired by analog film.";
    ui_items = "Linear (Engine Raw Luma)\0Target: sRGB Piecewise\0Target: Gamma 2.2\0Target: Gamma 2.4\0Target: Gamma 2.6\0Target: BT.1886\0MPR: Standard (Gamma 2.0)\0MPR: Cinematic (Soft 2.2)\0MPR: Cinematic (Soft 2.4)\0MPR: Film Density (Deep 2.2)\0MPR: Film Density (Deep 2.4)\0Target: Gamma 3.142 (Photometric Pi)\0";
> = 2;

uniform float fBlackLevel < 
    ui_category = "4. SDR Tone Map Selection";
    ui_type = "slider";
    ui_label = "BT.1886 Black Level"; 
    ui_tooltip = "Only active when 'Target: BT.1886' is selected.\n"
                 "Adjusts the shadow curve based on the physical black level of the display (in Nits).";
    ui_step = 0.001; ui_min = 0.00; ui_max = 0.50;
> = 0.05;

// ------------------------------------------------------------------------------------------------
// STAGE 5: HDR OUTPUT
// ------------------------------------------------------------------------------------------------

uniform bool bHDREnable < 
    ui_category = "5. HDR Output Ecosystem";
    ui_label = "ENABLE HDR OUTPUT"; 
    ui_tooltip = "Forces the pipeline into High Dynamic Range mode.\n\n"
                 "1. Disables Gamma correction (Linear Output).\n"
                 "2. Activates Rec.2020/P3 matrix support.\n"
                 "3. Unlocks peak brightness (Bypasses Safety Clip).";
> = false;

uniform bool bHDRGammaOverride < 
    ui_category = "5. HDR Output Ecosystem";
    ui_label = "Enable Gamma / Creative Density";
    ui_tooltip = "CREATIVE OVERRIDE:\n"
                 "Re-enables the 'Target Look' (Gamma/Density) controls inside HDR mode.\n"
                 "Use this to restore black depth and hit 'Filmic Density' even in HDR.\n"
                 "(Technically 'Double Gamma', but visually richer).";
> = false;

// ------------------------------------------------------------------------------------------------
// 2. MATH & FUNCTIONS
// ------------------------------------------------------------------------------------------------

float getLuminance(float3 rgb) { 
    return dot(rgb, float3(0.2126, 0.7152, 0.0722));
}

float3 GeneratePlugePattern(float2 texcoord) {
    float3 patternColor = float3(0.0, 0.0, 0.0);
    if (texcoord.y < 0.33) {
        patternColor = float3(texcoord.x, texcoord.x, texcoord.x);
    }
    else if (texcoord.y < 0.66) {
        float steps = floor(texcoord.x * 11.0) / 10.0;
        patternColor = float3(steps, steps, steps);
    }
    else {
        patternColor = float3(0.5, 0.5, 0.5);
        if (texcoord.x < 0.25) {
            patternColor = float3(0.0, 0.0, 0.0);
            if (texcoord.x > 0.10 && texcoord.x < 0.15) patternColor = float3(0.02, 0.02, 0.02);
        }
        if (texcoord.x > 0.75) {
            patternColor = float3(1.0, 1.0, 1.0);
            if (texcoord.x > 0.85 && texcoord.x < 0.90) patternColor = float3(0.98, 0.98, 0.98);
        }
    }
    return patternColor;
}

// --------------------------------------------------------------------------------------------
// >>> GRADIENT-SAFE LOGIC <<<
// --------------------------------------------------------------------------------------------

float ApplySplitContrast(float val, float pivot, float contrast) {
    pivot = clamp(pivot, 0.001, 0.999);
    if (val < pivot) return pivot * pow(max(val / pivot, 0.0), contrast);
    else {
        float norm = (val - pivot) / (1.0 - pivot);
        return pivot + (1.0 - pivot) * pow(max(norm, 0.0), 1.0 / max(contrast, 0.001));
    }
}

float ApplySigmoidContrast(float val, float contrast) {
    // WARNING: THIS MATH WILL FAIL IF VAL > 1.0 (HDR)
    if (val < 0.5) {
        return 0.5 * pow(2.0 * val, contrast);
    } else {
        return 1.0 - 0.5 * pow(2.0 * (1.0 - val), contrast);
    }
}

float3 ApplyContrastController(float3 c) {
    if (iContrastMode == 0) return c;
    float3 res = c;
    float con = 1.0;
    
    // MATH FIX: Restore the power scaling from the reference file.
    if (iContrastMode == 1) { 
        con = fTargetDensity; // Sigmoid uses raw density
    }
    else if (iContrastMode == 2) { 
        // Triple Stack: Cube root scaling
        con = pow(max(fTargetDensity, 1.0), 0.3333); 
    }
    else if (iContrastMode == 3) { 
        // Quad Stack: Fourth root scaling
        con = pow(max(fTargetDensity, 1.0), 0.25);
    }

    if (iContrastMode == 1) { // Sigmoid
        res.r = ApplySigmoidContrast(res.r, con);
        res.g = ApplySigmoidContrast(res.g, con);
        res.b = ApplySigmoidContrast(res.b, con);
    }
    else if (iContrastMode == 3) { // Quad Stack
        float p[4] = {0.31681, 0.50000, 0.80621, 0.90000};
        for(int i=0; i<4; i++) {
            res.r = ApplySplitContrast(res.r, p[i], con);
            res.g = ApplySplitContrast(res.g, p[i], con);
            res.b = ApplySplitContrast(res.b, p[i], con);
        }
    }
    else { // Triple Stack (Default/Legacy)
        float p[3] = {0.31681, 0.50000, 0.80621};
        for(int i=0; i<3; i++) {
            res.r = ApplySplitContrast(res.r, p[i], con);
            res.g = ApplySplitContrast(res.g, p[i], con);
            res.b = ApplySplitContrast(res.b, p[i], con);
        }
    }

    if (fHighlightDensity > 0.0) {
        float3 denseCurve = sqrt(max(res, 0.0)) * res;
        res = lerp(res, denseCurve, fHighlightDensity);
    }
    return res;
}

// --------------------------------------------------------------------------------------------
// >>> TONE MAPPING & COLOR UTILS <<<
// --------------------------------------------------------------------------------------------

float3 ApplyCompression(float3 color) {
    // Mode is always "MPR Physics" if this function is called.
    return sqrt(max(color, 0.0));
}

float3 GetMPRCurve(float3 c) { return sqrt(max(c, 0.0)); }

float3 LinearToSRGB(float3 linearCol) {
    float3 cutoff = 0.0031308;
    float3 linearSegment = 12.92 * linearCol;
    float3 expSegment = 1.055 * pow(abs(linearCol), 1.0/2.4) - 0.055;
    return lerp(linearSegment, expSegment, step(cutoff, linearCol));
}

float3 LinearToBT1886(float3 linearCol, float blackNits) {
    float gamma = 2.4;
    float Lb = blackNits / 100.0; 
    float n = pow(1.0, 1.0/gamma) - pow(Lb, 1.0/gamma);
    float a = pow(n, gamma);
    float b = pow(Lb, 1.0/gamma) / n;
    return max(pow(max(linearCol / a, 0.0), 1.0/gamma) - b, 0.0);
}

// --------------------------------------------------------------------------------------------
// >>> GAMUT MAPPING LOGIC (Exact Reference Copy) <<<
// --------------------------------------------------------------------------------------------

float3 GamutMap_709_to_P3(float3 c) {
    return float3(0.8225*c.r + 0.1775*c.g, 0.0332*c.r + 0.9668*c.g, 0.0171*c.r + 0.0724*c.g + 0.9105*c.b);
}

float3 GamutMap_709_to_2020(float3 c) {
    return float3(0.6274*c.r + 0.3293*c.g + 0.0433*c.b, 0.0691*c.r + 0.9195*c.g + 0.0114*c.b, 0.0164*c.r + 0.0880*c.g + 0.8956*c.b);
}

// ------------------------------------------------------------------------------------------------
// 3. MAIN SHADER
// ------------------------------------------------------------------------------------------------

float4 PS_MPR_Universal_ToneMap(float4 pos : SV_Position, float2 texcoord : TexCoord) : SV_Target {
    float3 color = tex2D(ReShade::BackBuffer, texcoord).rgb;
    if (iSignalMode == 1) color = GeneratePlugePattern(texcoord);
    if (bMasterBypass) return float4(color, 1.0);

    // =========================================================
    // >>> PRE-PROCESS: LUMINANCE SHARPNESS (Input Stage) <<<
    // =========================================================
    if (bEnableSharpness) {
        float3 original = color; // Already linear-ish from BackBuffer usually? ReShade gives gamma corrected usually.
        // Assuming Input is roughly standard gamma. 
        // Calculate Luma
        float luma = getLuminance(original);
        
        // Calculate Modulation (Mask)
        float distFromMid = abs(luma - fSharpnessMid);
        // Focus range: 2.0 (Default hardcoded in slider) -> mapped to power
        float falloff = pow(saturate(distFromMid), 2.0); // Hardcoded focus of 2.0 for simplicity
        float sharpFactor = saturate(1.0 - falloff);
        
        if (sharpFactor > 0.0) {
             float3 blurred = 0.0;
             float2 px = ReShade::PixelSize;
             // 3x3 Box Blur
             for (int y = -1; y <= 1; ++y) {
                for (int x = -1; x <= 1; ++x) {
                    blurred += tex2D(ReShade::BackBuffer, texcoord + float2(x, y) * px).rgb;
                }
             }
             blurred /= 9.0;
             
             float3 detail = original - blurred;
             color = original + (detail * fSharpnessInt * sharpFactor);
             color = max(color, 0.0); // Safety
        }
    }

    // STAGE 1: INPUT EXPOSURE
    if (bEnablePreRepair) {
        float exposureGain = 100.0 / max(fInputBalance, 1.0);
        color *= exposureGain;
    }
      
    // STAGE 2: APERTURE (LUMA - GLOBAL)
    float apertureGain = 100.0 / max(fAperture, 1.0);
    color *= apertureGain;
    
    // HEADROOM LOGIC (HDR ONLY)
    float headroom = 1.0;
    if (bHDREnable) headroom = 0.90;
    color *= headroom;

    // STAGE 2: TONE MAP
    if (!bBypassToneMap) color = ApplyCompression(color);

    // STAGE 2a: CONTRAST (Sigmoid / Density)
    color = ApplyContrastController(color);

    float3 finalOutput = color;

    // ----------------------------------------------------------------
    // STAGE 5: FINAL OUTPUT MANAGEMENT
    // ----------------------------------------------------------------

    float expansionGain = max(fPaperWhite, 80.0) / 80.0;

    // 1. GLOBAL LINEAR GAIN (Simple Brightness)
    finalOutput *= expansionGain;

    // =========================================================
    // >>> POST-PROCESS: LUMINANCE VIBRANCE (Mastering Stage) <<<
    // =========================================================
    if (bEnableVibrance) {
        // Vibrance logic adapted for Linear Space (HDR Safe)
        float luma = getLuminance(finalOutput);
        float sat = 0.0;
        float maxC = max(finalOutput.r, max(finalOutput.g, finalOutput.b));
        float minC = min(finalOutput.r, min(finalOutput.g, finalOutput.b));
        if (maxC > 0.0001) sat = (maxC - minC) / maxC;
        
        // Midpoint Mask
        float distFromMid = abs(luma - fVibranceMid);
        float falloff = pow(saturate(distFromMid), 2.0); // Fixed focus 2.0
        float lumaFactor = saturate(1.0 - falloff);
        
        // Saturation Mask (Boost dull colors more)
        float satFactor = saturate(1.0 - sat);
        
        float totalFactor = lumaFactor * satFactor * fVibranceInt;
        
        if (totalFactor > 0.0) {
            // Apply saturation boost (Linear Mix)
            // lerp(Greyscale, Color, Boost) -> Boost > 1.0 adds saturation
            finalOutput = lerp(luma.xxx, finalOutput, 1.0 + totalFactor);
        }
    }

    // 2. HDR PATH (MUST EXIT EARLY TO AVOID SDR SAFETY CLIP)
    if (bHDREnable) {
        
        // HYBRID MODE: APPLY GAMMA/DENSITY LOGIC IF OVERRIDE IS ON
        if (bHDRGammaOverride) {
             float sourceGamma = (iMonitorGamma == 1) ? 2.4 : (iMonitorGamma == 3 ? 2.6 : 2.2);
             if ((CalibrationMode >= 1 && CalibrationMode <= 5) || (CalibrationMode >= 7 && CalibrationMode <= 11)) { 
                float targetGamma = 2.2;
                if (CalibrationMode == 3 || CalibrationMode == 5 || CalibrationMode == 8 || CalibrationMode == 10) targetGamma = 2.4;
                if (CalibrationMode == 4) targetGamma = 2.6;
                if (CalibrationMode == 11) targetGamma = 3.146;

                float3 linearSignal = pow(abs(finalOutput), 2.2); // Treat input as "pseudo-2.2"
                float3 compensatedLinear = pow(max(linearSignal, 0.0), targetGamma / sourceGamma);

                // Re-apply calibration curve (This recovers the "Filmic Density" look)
                if (iMonitorGamma == 2 && CalibrationMode == 1) finalOutput = LinearToSRGB(compensatedLinear);
                else if (CalibrationMode == 5) finalOutput = LinearToBT1886(compensatedLinear, fBlackLevel);
                else finalOutput = pow(max(compensatedLinear, 0.0), 1.0 / sourceGamma);
                
                // MPR DEEP (FILMIC DENSITY)
                if (CalibrationMode == 9 || CalibrationMode == 10) {
                    float3 deepPass = sqrt(max(finalOutput, 0.0)) * finalOutput;
                    finalOutput = lerp(finalOutput, deepPass, 0.5);
                }
             }
        }

        if (fBlackFloor > 0.0001) finalOutput = max(finalOutput - fBlackFloor, 0.0) / (1.0 - fBlackFloor);

        // NATIVE HDR GAMUT (Exact Reference Logic)
        if (ColorSpaceMode == 1) finalOutput = GamutMap_709_to_P3(finalOutput);
        if (ColorSpaceMode == 2) finalOutput = GamutMap_709_to_2020(finalOutput);
        
        // *** CRITICAL FIX: EARLY RETURN FOR HDR ***
        return float4(finalOutput, 1.0);
    }
    
    // 3. SDR PATH
    else {
        float sourceGamma = (iMonitorGamma == 1) ? 2.4 : (iMonitorGamma == 3 ? 2.6 : 2.2);
        
        // UNIFIED GAMMA BLOCK
        if ((CalibrationMode >= 1 && CalibrationMode <= 5) || (CalibrationMode >= 7 && CalibrationMode <= 11)) { 
            float targetGamma = 2.2;
            if (CalibrationMode == 3 || CalibrationMode == 5 || CalibrationMode == 8 || CalibrationMode == 10) targetGamma = 2.4;
            if (CalibrationMode == 4) targetGamma = 2.6;
            if (CalibrationMode == 11) targetGamma = 3.146;

            float3 linearSignal = pow(abs(finalOutput), 2.2);
            float3 compensatedLinear = pow(max(linearSignal, 0.0), targetGamma / sourceGamma);

            if (iMonitorGamma == 2 && CalibrationMode == 1) finalOutput = LinearToSRGB(compensatedLinear);
            else if (CalibrationMode == 5) finalOutput = LinearToBT1886(compensatedLinear, fBlackLevel);
            else finalOutput = pow(max(compensatedLinear, 0.0), 1.0 / sourceGamma);

            // MPR DEEP
            if (CalibrationMode == 9 || CalibrationMode == 10) {
                float3 deepPass = sqrt(max(finalOutput, 0.0)) * finalOutput;
                finalOutput = lerp(finalOutput, deepPass, 0.5);
            }
        }
        
        // MPR Standard
        if (CalibrationMode == 6) {
             finalOutput = GetMPRCurve(finalOutput);
        }

        if (fBlackFloor > 0.0001) finalOutput = max(finalOutput - fBlackFloor, 0.0) / (1.0 - fBlackFloor);
        
        if (ColorSpaceMode != 0) {
             float3 lin = pow(abs(finalOutput), 2.2);
             if (ColorSpaceMode == 1) lin = GamutMap_709_to_P3(lin);
             if (ColorSpaceMode == 2) lin = GamutMap_709_to_2020(lin);
             finalOutput = pow(abs(lin), 1.0/2.2);    
        }
    }

    // 5. SAFETY & DEBUG (SDR ONLY)
    // The Safety Mode here acts as the "Ceiling" for the Debug Test.
    // MODE 0: 0.992 (Standard). MODE 1: 0.900 (OLED 10% Buffer). MODE 2: 100.0 (Uncapped).
    float safetyLimit = (iSafetyMode == 0) ? 0.992 : (iSafetyMode == 1 ? 0.900 : 100.0);
    
    if (bShowClipping) {
        float peak = max(finalOutput.r, max(finalOutput.g, finalOutput.b));
        // FIX: Using Magenta (1,0,1) instead of Blue (0,0,1) for better visibility
        if (peak >= safetyLimit) return (getLuminance(finalOutput) >= safetyLimit * 0.98) ? float4(1,0,0,1) : float4(1,0,1,1); 
    }

    if (iSafetyMode < 2) finalOutput = min(finalOutput, safetyLimit);
    
    return float4(finalOutput, 1.0);
}

technique MPR_Universal_ToneMap < ui_label = "MPR Universal ToneMap (Tuned Master)"; > {
    pass MainRender { VertexShader = PostProcessVS; PixelShader = PS_MPR_Universal_ToneMap; }
}