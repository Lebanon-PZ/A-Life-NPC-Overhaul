-- Camera check for the world-anchored overlays (head glyphs, hover text, floating sign text, popups).
-- They all project with the isometric maths, which is wrong in Project Viewpoint's 3D views: the text
-- slid around the screen instead of sitting over the head. Until there is a real projection for that camera
-- they hide while 3D is on (Viewpoint puts its own over-head speech there) instead of drawing in the wrong place.
-- Detection is the same call the Viewpoint companion mods use: Viewpoint.View.next() names the view a key
-- press would switch to, "first" = the 3D view is off.
ALifeView = ALifeView or {}
local V = ALifeView

function V.in3D()
    local vp = rawget(_G, "Viewpoint")
    local view = type(vp) == "table" and vp.View or nil
    if view == nil then return false end
    local fn = view.next
    if type(fn) ~= "function" then return false end
    local ok, nextView = pcall(fn)
    return ok and nextView ~= nil and nextView ~= "first"
end

print("[ALifeView] ready pre-1.0: overlays hide in Viewpoint 3D")
