-- Les deux boutons de Cadence : l'intro (au pied de la jambe) et la boucle (au centre du rond). Chacun joue sa liste, un
-- appui par sort, par une /castsequence réécrite hors combat : elle bute sur un sort pas prêt, et repart du début en sortie
-- de combat et au changement de cible. Sa touche, choisie en le survolant hors combat, passe devant celle des barres.
local _, ns = ...
local TIR, BAGUETTE = 75, 5019
local boutons = {}

-- La macro d'une liste du rho : { texte, sequence (nil s'il n'y a pas de suite), etapes = { id… }, refus = { nom… } }.
-- Les sorts en suite ; devant, ce qui se rejoue sans dommage à chaque appui (/petattack, /startattack) ; derrière, le Tir
-- automatique ou la baguette (« ! » : relancé sans s'arrêter). Une macro qu'on ne sait pas mettre en suite est refusée.
-- survol : chaque ligne vise d'abord l'ennemi sous la souris, sinon la cible ([@mouseover,harm,nodead][]).
-- ponytail: les sorts par leur nom, donc au plus haut rang connu.
local SURVOL = "[@mouseover,harm,nodead][] "
function ns.Suite(liste, survol)
  local c = survol and SURVOL or ""
  local devant, noms, etapes, derriere, refus, vu = {}, {}, {}, {}, {}, {}
  local function ligne(t, l) if not vu[l] then vu[l] = true; t[#t + 1] = l end end
  local function etape(nom, id) noms[#noms + 1] = nom; etapes[#etapes + 1] = id or 0 end
  for _, e in ipairs(liste) do
    local m = type(e) == "string" and e:match("^m:(.*)")
    if m then
      local corps = select(3, GetMacroInfo(m))
      local av, sorts, ap, ok = {}, {}, {}, corps ~= nil
      for l in (corps or ""):gmatch("[^\r\n]+") do
        local cmd, reste = l:match("^%s*(/%S+)%s*(.-)%s*$")
        cmd = cmd and cmd:lower()
        if cmd == "/petattack" or cmd == "/startattack" then
          av[#av + 1] = (survol and reste == "") and cmd .. " " .. SURVOL:sub(1, -2) or l
        elseif (cmd == "/cast" or cmd == "/lancer") and reste ~= "" and not reste:find("[%[;,]") then
          if reste:sub(1, 1) == "!" then ap[#ap + 1] = "/cast " .. c .. reste else sorts[#sorts + 1] = reste end
        elseif cmd then ok = false end -- une condition, un changement de cible… : pas dans une suite
      end
      if ok and #sorts <= 1 then
        for _, l in ipairs(av) do ligne(devant, l) end
        if sorts[1] then etape(sorts[1], ns.Sort(e)) end
        for _, l in ipairs(ap) do ligne(derriere, l) end
      else refus[#refus + 1] = m end
    elseif e == TIR or e == BAGUETTE then ligne(derriere, "/cast " .. c .. "!" .. ns.Nom(e))
    else etape(ns.Nom(e), e) end
  end
  local s = { etapes = etapes, refus = refus }
  local lignes = {}
  for _, l in ipairs(devant) do lignes[#lignes + 1] = l end
  if #noms > 0 then
    s.sequence = "reset=combat/target " .. table.concat(noms, ", ")
    lignes[#lignes + 1] = "/castsequence " .. c .. s.sequence
  end
  for _, l in ipairs(derriere) do lignes[#lignes + 1] = l end
  s.texte = table.concat(lignes, "\n")
  s.tropLong = #s.texte > 255 -- la limite d'une macro
  return s
end

-- La suite d'une partie du rho ; la boucle vide d'un tireur est son tir qui se répète.
local function suite(cle)
  local liste = CadenceDB and CadenceDB[cle] or {}
  if cle == "boucle" and #liste == 0 and ns.TourTir() > 0 then
    liste = { select(2, UnitClass("player")) == "HUNTER" and TIR or BAGUETTE }
  end
  return ns.Suite(liste, CadenceDB and CadenceDB.survol), liste[1]
end

-- Ce que les boutons ne savent pas jouer, en phrases (sous le rho, en construction).
function ns.ExpliquerBoutons()
  local l = {}
  for _, cle in ipairs({ "intro", "boucle" }) do
    local s = suite(cle)
    for _, m in ipairs(s.refus) do
      l[#l + 1] = format("|cffff4040%s|r : macro trop compliquée, le bouton ne la joue pas.", m)
    end
    if s.tropLong then l[#l + 1] = format("|cffff4040Trop de sorts|r pour le bouton de %s.",
      cle == "intro" and "l'intro" or "la boucle") end
  end
  return table.concat(l, "\n")
end

-- Réécrit les macros et les touches, hors combat (boutons sécurisés).
function ns.EcrireBoutons()
  if InCombatLockdown() or not CadenceDB then return end
  if CadenceFrame and CadenceFrame.survol then CadenceFrame.survol:SetChecked(CadenceDB.survol or false) end
  for cle, b in pairs(boutons) do
    local s, premier = suite(cle)
    b.suite, b.premier = s, premier
    local jouable = s.texte ~= "" and not s.tropLong
    b:SetAttribute("macrotext1", jouable and s.texte or nil)
    b:SetShown(jouable)
    local touche = CadenceDB.touches and CadenceDB.touches[cle]
    ClearOverrideBindings(b)
    if touche and jouable then SetOverrideBindingClick(b, true, touche, b:GetName(), "LeftButton") end
    b.touche:SetText(touche and GetBindingText(touche, true) or "")
    ns.MontrerSort(b)
  end
end

function ns.MontrerRecharge(cd, id)
  local d = id and C_Spell.GetSpellCooldownDuration and C_Spell.GetSpellCooldownDuration(id)
  if d then cd:SetCooldownFromDurationObject(d, true) else cd:Clear() end -- une durée secrète va telle quelle
end

-- Le prochain sort de la suite, demandé au jeu : c'est ce que l'appui lancera.
function ns.MontrerSort(b)
  local s = b.suite
  if not s then return end
  local i = s.sequence and QueryCastSequence and QueryCastSequence(s.sequence) or 1
  local id = s.etapes[i]
  if id == 0 then id = nil end
  b.sort = id
  local e = id or b.premier
  b.tex:SetTexture(e and ns.Icone(e) or 134400)
  ns.MontrerRecharge(b.cd, id)
end

-- La touche d'un bouton (nil : aucune). Une touche ne sert qu'à un bouton.
function ns.Touche(cle, touche)
  CadenceDB.touches = CadenceDB.touches or {}
  for k, v in pairs(CadenceDB.touches) do if v == touche then CadenceDB.touches[k] = nil end end
  CadenceDB.touches[cle] = touche
  ns.EcrireBoutons()
end

-- Se déplacer, parler : jamais pris par un bouton survolé par mégarde.
local function gardee(action)
  return action and (action:find("^MOVE") or action:find("^STRAFE") or action:find("^TURN") or action == "JUMP"
    or action:find("^OPENCHAT") or action == "TOGGLEAUTORUN") and true or false
end
local SEULS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1, UNKNOWN = 1 }
function ns.ToucheAppuyee(cle, key)
  if InCombatLockdown() or SEULS[key] then return false end
  if key == "ESCAPE" then
    if not (CadenceDB.touches and CadenceDB.touches[cle]) then return false end -- rien à enlever : le menu du jeu
    ns.Touche(cle, nil)
    return true
  end
  local touche = CreateKeyChordStringUsingMetaKeyState and CreateKeyChordStringUsingMetaKeyState(key) or key
  if gardee(GetBindingAction(touche)) then return false end
  ns.Touche(cle, touche)
  return true
end

local capteur = CreateFrame("Frame", nil, UIParent) -- écoute le clavier tant qu'un bouton est survolé, hors combat
capteur:Hide()
capteur:EnableKeyboard(true)
capteur:SetScript("OnKeyDown", function(self, key)
  if InCombatLockdown() then return end
  self:SetPropagateKeyboardInput(not ns.ToucheAppuyee(self.cle, key))
end)

local function bulle(b)
  GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
  if b.sort then GameTooltip:SetSpellByID(b.sort) else GameTooltip:SetText(b.nom) end
  GameTooltip:AddLine(b.nom .. " : un appui par sort", 1, 0.82, 0)
  if not InCombatLockdown() then
    GameTooltip:AddLine("Appuie sur une touche pour la lui donner (Échap : l'enlever)", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:Show()
end

-- Crée les deux boutons sur la fenêtre f (hors combat). Enfants de f, pas de sa toile : le jeu fige en combat la fenêtre
-- qui les porte, mais pas la toile, qui continue à se dessiner.
function ns.CreerBoutons(f)
  local function creer(cle, nom, global, taille)
    local b = CreateFrame("Button", global, f, "SecureActionButtonTemplate")
    boutons[cle] = b
    b.nom = nom
    b:SetSize(taille, taille)
    b:SetFrameLevel(f:GetFrameLevel() + 20)
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("useOnKeyDown", GetCVarBool("ActionButtonUseKeyDown"))
    b:SetAttribute("type1", "macro")
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    local bord = b:CreateTexture(nil, "BACKGROUND")
    bord:SetPoint("TOPLEFT", -2, 2)
    bord:SetPoint("BOTTOMRIGHT", 2, -2)
    bord:SetColorTexture(1, 0.82, 0)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    local haut = CreateFrame("Frame", nil, b) -- la touche, au-dessus de la recharge
    haut:SetAllPoints()
    haut:SetFrameLevel(b.cd:GetFrameLevel() + 1)
    b.touche = haut:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.touche:SetPoint("TOPRIGHT", -2, -2)
    b:SetScript("OnEnter", function(self)
      if not InCombatLockdown() then capteur.cle = cle; capteur:Show() end
      bulle(self)
    end)
    b:SetScript("OnLeave", function() capteur:Hide(); GameTooltip_Hide() end)
    b:HookScript("OnHide", function() capteur:Hide() end)
    b:HookScript("OnMouseDown", function(_, bouton)
      local n = bouton == "MiddleButton" and 3 or tonumber(bouton:match("^Button(%d+)$"))
      if n then ns.ToucheAppuyee(cle, "BUTTON" .. n) end
    end)
    b:SetScript("OnReceiveDrag", function() ns.Deposer(CadenceDB[cle]) end)
    local t = 0
    b:SetScript("OnUpdate", function(self, dt)
      t = t + dt
      if t > 0.1 then t = 0; ns.MontrerSort(self) end
    end)
    return b
  end
  -- La case « Sous la souris », hors combat seulement : les deux boutons visent l'ennemi survolé avant la cible.
  local survol = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  f.survol = survol
  survol:SetSize(24, 24)
  survol:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -26)
  survol.texte = survol:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  survol.texte:SetPoint("LEFT", survol, "RIGHT", 0, 1)
  survol.texte:SetText("Sous la souris")
  survol:SetScript("OnClick", function(self)
    if InCombatLockdown() then self:SetChecked(CadenceDB.survol or false); return end
    CadenceDB.survol = self:GetChecked() or nil
    ns.EcrireBoutons()
  end)
  survol:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Sous la souris")
    GameTooltip:AddLine("Les boutons de l'intro et de la boucle lancent sur l'ennemi sous la souris s'il y en a un, sinon sur la cible.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  survol:SetScript("OnLeave", GameTooltip_Hide)
  survol:SetScript("OnShow", function(self) self:SetChecked(CadenceDB and CadenceDB.survol or false) end)
  f.boucle = creer("boucle", "La boucle", "CadenceBoucle", 40)
  f.intro = creer("intro", "L'intro", "CadenceIntro", 34)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "SPELLS_CHANGED", "UPDATE_MACROS", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
  "PLAYER_EQUIPMENT_CHANGED" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, e)
  local f = CadenceFrame
  if not f then return end
  if e == "PLAYER_REGEN_DISABLED" then -- juste avant que le jeu fige la fenêtre : ni croix ni déplacement en combat
    capteur:Hide()
    f.survol:Hide()
    f:StopMovingOrSizing()
    f:RegisterForDrag()
    f.CloseButton:Disable()
    return
  elseif e == "PLAYER_REGEN_ENABLED" then
    f:RegisterForDrag("LeftButton")
    f.CloseButton:Enable()
    f.survol:Show()
  end
  ns.EcrireBoutons()
end)
