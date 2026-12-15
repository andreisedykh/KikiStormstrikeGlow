local _, class = UnitClass("player")
if class ~= "SHAMAN" then return end

local spell = 17364
local bars = {"Action", "MultiBarBottomLeft", "MultiBarBottomRight",
    "MultiBarLeft", "MultiBarRight", "MultiBar5", "MultiBar6", "MultiBar7"}
local alerts, active = {}, {}
local events = CreateFrame("Frame")
local dirty, timer, deadline

local function readable(v)
    return not issecretvalue or not issecretvalue(v)
end

local function matches(slot)
    if not readable(slot) or not slot or slot <= 0 then return false end
    local kind, id, sub, actual = GetActionInfo(slot)
    if not readable(kind) or not readable(id) then return false end
    if kind == "spell" then
        return id == spell or (readable(actual) and actual == spell)
    end
    if kind == "macro" and readable(sub) then
        if sub == "spell" then return id == spell end
        if id and GetMacroSpell then
            local resolved = GetMacroSpell(id)
            return readable(resolved) and resolved == spell
        end
    end
    return false
end

-- Keep our own frame and animation separate from Blizzard's proc glow.
local function animate(f)
    f.ProcStartAnim:Play()
end

local function display(b, f, ready)
    f.ready = ready
    if not ready or not b:IsVisible() then
        f:Hide()
        return
    end
    local scale = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
    f:SetSize(b:GetWidth() * scale * 1.45, b:GetHeight() * scale * 1.45)
    f:SetAlpha(b:GetEffectiveAlpha() / math.max(0.001, UIParent:GetEffectiveAlpha()))
    f:SetFrameStrata(b:GetFrameStrata())
    f:SetFrameLevel(b:GetFrameLevel() + 6)
    f:Show()
end

local function makeAlert(b)
    local f = CreateFrame("Frame", nil, UIParent)
    f:Hide()
    f:EnableMouse(false)
    f:SetPoint("CENTER", b, "CENTER")
    local border = f:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    border:SetBlendMode("ADD")
    border:SetVertexColor(1, 0.75, 0.1)

    local ok, a = pcall(CreateFrame, "Frame", nil, f, "ActionButtonSpellAlertTemplate")
    if ok and a and a.ProcStartAnim and a.ProcLoop then
        a:EnableMouse(false)
        a:SetAllPoints(f)
        if a.ProcAltGlow then a.ProcAltGlow:Hide() end
        a:SetScript("OnShow", function(self)
            if not pcall(animate, self) then
                self:Hide()
                border:Show()
            end
        end)
        a:SetScript("OnHide", function(self)
            self.ProcStartAnim:Stop()
            self.ProcLoop:Stop()
        end)
        border:Hide()
        a:Show()
    elseif ok and a then
        a:Hide()
    end
    b:HookScript("OnHide", function() f:Hide() end)
    b:HookScript("OnShow", function()
        if active[b] and f.ready then pcall(display, b, f, true) end
    end)
    return f
end

local function inspect(b)
    if b:IsForbidden() then return end
    local slot = b.action
    if not readable(slot) then return end
    if not slot then slot = tonumber(b:GetAttribute("action")) end
    if type(slot) == "number" and matches(slot) then
        alerts[b] = alerts[b] or makeAlert(b)
        active[b] = true
    end
end

local function scan()
    wipe(active)
    for _, prefix in ipairs(bars) do
        for i = 1, 12 do
            local b = _G[prefix .. "Button" .. i]
            if b then pcall(inspect, b) end
        end
    end
    for b, f in pairs(alerts) do
        if not active[b] then
            f.ready = false
            f:Hide()
        end
    end
end

local function cooldown()
    local cd = C_Spell.GetSpellCooldown(spell)
    if not cd or not readable(cd.duration) or not readable(cd.startTime)
        or not readable(cd.isEnabled) or cd.isEnabled == false then
        return false
    end
    local finish = cd.startTime + cd.duration
    if cd.duration <= 1.51 or finish <= GetTime() then
        return true
    end
    return false, finish
end

local refresh
local function expired()
    timer, deadline = nil, nil
    refresh()
end

refresh = function()
    if dirty then
        dirty = false
        scan()
    end
    local ready, finish = false, nil
    if next(active) then
        local ok, available, ends = pcall(cooldown)
        if ok then ready, finish = available, ends end
    end
    if finish ~= deadline then
        if timer then timer:Cancel() end
        deadline = finish
        timer = nil
        if finish then
            local delay = math.max(0.03, finish - GetTime() + 0.02)
            timer = C_Timer.NewTimer(delay, expired)
        end
    end
    for b in pairs(active) do
        local f = alerts[b]
        if not pcall(display, b, f, ready) then
            f.ready = false
            f:Hide()
        end
    end
end

events:SetScript("OnEvent", function(_, event)
    if event ~= "SPELL_UPDATE_COOLDOWN" and event ~= "ACTIONBAR_UPDATE_COOLDOWN" then
        dirty = true
    end
    refresh()
end)
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED",
    "ACTIONBAR_PAGE_CHANGED", "UPDATE_MACROS", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED",
    "UI_SCALE_CHANGED", "SPELL_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_COOLDOWN"}) do
    events:RegisterEvent(event)
end
