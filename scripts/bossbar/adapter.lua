BossBarAdapter = BossBarAdapter or {}

if not BossBarAdapter.installed then
  local previousInit = init

  function init()
    if previousInit then previousInit() end
    monster.setDamageBar("Special")
  end

  BossBarAdapter.installed = true
end
