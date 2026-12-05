FlecityCamera = {}
local F = FlecityCamera
F.Limits = {
    fov={20,85}, focus={0.3,100}, focusWidth={0.2,20}, blur={0,1},
    exposure={-2,2}, saturation={0,1.5}, warmth={-1,1}
}
F.Defaults = {
    fov=55, focus=5, focusWidth=2, blur=0,
    exposure=0, saturation=1, warmth=0, filter='natural'
}
F.Presets = {
    natural={exposure=0, saturation=1, warmth=0, noise=0, vignette=0},
    warm={exposure=0.1, saturation=0.95, warmth=0.5, noise=0, vignette=0},
    cool={exposure=0, saturation=0.85, warmth=-0.5, noise=0, vignette=0},
    film={exposure=-0.15, saturation=0.8, warmth=0.25, noise=0.08, vignette=0.3},
    mono={exposure=0, saturation=0, warmth=0, noise=0, vignette=0.15}
}

function F.Copy(value)
    local result = {}
    for k,v in pairs(value) do result[k] = v end
    return result
end

-- Validate the whole patch before applying anything. No arbitrary timecycle
-- names/variables, executable input, NaN, infinity or partial updates.
function F.Normalize(patch, current)
    if type(patch) ~= 'table' then return nil, 'INVALID_SETTINGS' end
    local nextValue = F.Copy(current or F.Defaults)
    for key,value in pairs(patch) do
        if key == 'filter' then
            if type(value) ~= 'string' or not F.Presets[value] then return nil, 'INVALID_FILTER' end
        else
            local limit = F.Limits[key]
            if not limit or type(value) ~= 'number' or value ~= value
                or value < limit[1] or value > limit[2] then
                return nil, 'INVALID_SETTINGS'
            end
        end
        nextValue[key] = value
    end
    return nextValue
end

function F.Visual(settings)
    local p = F.Presets[settings.filter]
    local warmth = math.max(-1, math.min(1, settings.warmth + p.warmth))
    return {
        postfx_exposure = settings.exposure + p.exposure,
        -- GTA calls this desaturation, but 0 is monochrome and 1 full colour.
        postfx_desaturation = settings.saturation * p.saturation,
        postfx_correct_col_r = 1 + warmth * 0.15,
        postfx_correct_col_g = 1,
        postfx_correct_col_b = 1 - warmth * 0.15,
        postfx_noise = p.noise,
        postfx_vignetting_intensity = p.vignette
    }
end
