-- These affect only the local HUD, in UMG units. Values apply after relaunch.
return {
    -- Keep the game's font, scale, pivot and vertical stacking.
    offsetX = 32, -- set to 0 for the exact original position
    offsetY = 0,
    colorFrame = true, -- reuse the outline gradient and the rounded border only
    showByline = true, -- visible in story entry details, independent of HUD styling
    rememberBylines = true, -- local display names + tint, only for verified host saves
    showDistance = false, -- opt in with ss_distance on for the current session
    diagnostics = true, -- reason codes only, no player names or entry text
}
