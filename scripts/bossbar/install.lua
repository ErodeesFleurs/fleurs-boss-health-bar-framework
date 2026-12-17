local REGISTRY = "/interface/bossbar/registry.config"
local PATCH = "/scripts/bossbar/attach.patch"

local registry = assets.json(REGISTRY)
local wanted = BossBarDefinitions(registry.bosses or {}, false)
local filenames, remaining = {}, 0
for kind, record in pairs(wanted) do
  if record.forced then
    filenames[kind:lower() .. ".monstertype"] = true
    remaining = remaining + 1
  else
    wanted[kind] = nil
  end
end
if remaining == 0 then return end

local function inspect(path)
  -- Query just the patched type, not the full monster config across the Lua bridge.
  local ok, kind = pcall(assets.json, path .. ":type")
  if not ok then
    sb.logWarn("[BossBar] could not read type from %s: %s", path, tostring(kind))
  elseif wanted[kind] then
    if not assets.patch(path, PATCH) then
      sb.logError("[BossBar] could not register patch for %s (%s)", path, wanted[kind].key)
    end
    wanted[kind] = nil
    remaining = remaining - 1
  end
end

-- Filenames are hints only. Try them first to avoid loading unrelated monsters
-- in the common case. The engine indexes .monstertype files in any directory.
local paths = assets.byExtension("monstertype")
local count = #paths
for i = 1, count do
  local path = paths[i]
  if filenames[path:match("[^/]+$"):lower()] then
    paths[i] = nil
    inspect(path)
    if remaining == 0 then return end
  end
end
for i = 1, count do
  if paths[i] then
    inspect(paths[i])
    if remaining == 0 then return end
  end
end

for kind, record in pairs(wanted) do
  sb.logWarn("[BossBar] no .monstertype with type %s for %s (activation: forced)", kind, record.key)
end
