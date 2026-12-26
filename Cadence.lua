-- Cadence : la rotation dessinée en rho. La jambe porte l'intro (jouée une fois, de bas en haut), le rond porte la boucle
-- (le sens des aiguilles d'une montre, depuis le point d'entrée, à gauche, où la jambe arrive par la tangente). Le rond
-- garde sa taille : chaque sort y prend un arc à sa durée, et la durée du tour s'affiche au centre.
-- Glossaire : research/rotation-graphe/CONTEXT.md (atelier).
local _, ns = ...
_G.Cadence = ns -- pour les tests du simulateur

local GCD = 1.5
local TIR = 75 -- le Tir automatique : hors recharge globale, il part tout seul à la vitesse de l'arme
local VISEE = 0.5 -- sa visée, immobile, avant chaque tir (0,52 s mesurés en jeu le 06/12)
local BAGUETTE = 5019 -- Tir (baguette) : se répète seul à la vitesse de l'arme
local db -- définie plus bas
local f -- la fenêtre, créée au premier /cadence
local R, CX, CY = 90, 150, -150 -- le rond : rayon, centre (depuis le haut à gauche de la fenêtre)
local JAMBE = 230 -- longueur de la jambe sous le centre du rond

-- Une entrée du rho : un sort (son id) ou une macro ("m:<nom>"). Une macro vaut le sort qu'elle lance (GetMacroSpell) ;
-- sans sort (cibler, envoyer le familier), elle ne prend pas de temps et le jeu ne l'annonce pas.
local function macro(e) return type(e) == "string" and e:match("^m:(.*)") or nil end
function ns.Sort(e)
  local m = macro(e)
  if not m then return e end
  local i = GetMacroIndexByName(m)
  if not i or i == 0 then return nil end
  local a, _, c = GetMacroSpell(i)
  return type(a) == "number" and a or c -- l'id, en tête ou en 3e selon le client
end
function ns.Nom(e) return macro(e) or C_Spell.GetSpellName(e) or ("sort " .. tostring(e)) end
function ns.Icone(e)
  local m = macro(e)
  if m then return select(2, GetMacroInfo(m)) or 134400 end
  return C_Spell.GetSpellTexture(e) or 134400
end

-- La vitesse de l'arme à distance (0 sans arme). Secrète en combat : la dernière lue hors combat sert.
function ns.Arme()
  local v = UnitRangedDamage("player")
  if not (issecretvalue and issecretvalue(v)) then ns.arme = v or 0 end
  return ns.arme or 0
end
local function chasseur() return select(2, UnitClass("player")) == "HUNTER" end
local TIREURS = { HUNTER = true, PRIEST = true, MAGE = true, WARLOCK = true }
-- Sans sort dans la boucle, le rond est le tir qui se répète (arc ou baguette) : un tour = un tir.
function ns.TourTir() return TIREURS[select(2, UnitClass("player"))] and ns.Arme() or 0 end

-- La baguette est-elle dans le rho (elle-même ou par une macro) ?
local function estBaguette(e) return ns.Sort(e) == BAGUETTE end
local function aBaguette(d)
  for _, l in ipairs({ d.intro, d.boucle }) do
    for _, e in ipairs(l) do if estBaguette(e) then return true end end
  end
  return false
end

-- Durée d'une entrée dans le tour (son incantation, au moins la recharge globale ; 0 pour une macro sans sort) et sa
-- recharge propre, en secondes.
function ns.Info(e)
  local id = ns.Sort(e)
  if not id or id == TIR then return 0, 0, 0 end
  if id == BAGUETTE then return math.max(ns.Arme(), GCD), 0, 0 end
  local i = C_Spell.GetSpellInfo(id)
  local cd = GetSpellBaseCooldown and GetSpellBaseCooldown(id) or 0
  local incant = math.max(i and i.castTime or 0, 0) / 1000 -- le jeu rend -1000000 pour certains sorts (vu le 07/12)
  local canal = incant == 0 and ns.Canal(id) > 0 -- une canalisation (Fouet mental) : sa durée, apprise en jeu
  if canal then incant = ns.Canal(id) end
  return math.max(incant, GCD), (cd or 0) / 1000, incant, canal
end

-- La durée d'une canalisation, que le jeu ne donne pas avant de la lancer : notée par son nom à chaque début de
-- canalisation (UNIT_SPELLCAST_CHANNEL_START), 0 tant qu'on ne l'a jamais lancée.
function ns.Canal(id)
  local nom = C_Spell.GetSpellName(id)
  return nom and CadenceDB and CadenceDB.canal and CadenceDB.canal[nom] or 0
end
function ns.NoterCanal()
  local nom, _, _, debut, fin = UnitChannelInfo("player")
  if not nom or (issecretvalue and (issecretvalue(debut) or issecretvalue(fin))) then return end
  local d = math.floor((fin - debut) / 100 + 0.5) / 10
  db().canal = db().canal or {}
  if db().canal[nom] ~= d then db().canal[nom] = d; ns.Rafraichir() end
end

-- La boucle calculée, jouée en rond jusqu'à ce que le tour se stabilise : chaque sort part dès que le précédent a fini
-- et que sa propre recharge est passée ; s'il n'est pas prêt, on l'attend (attente, du temps perdu, compté dans le
-- tour). Pour chaque sort : son début (le premier à 0, à l'entrée), son attente juste avant, sa durée, sa recharge,
-- l'écart jusqu'à son retour, et fin (là où le suivant part, attente comprise). info(id) → durée, recharge, incantation.
function ns.Calculer(ids, info)
  info = info or ns.Info
  local n = #ids
  if n == 0 then return {}, 0 end
  local infos = {}
  for i, id in ipairs(ids) do infos[i] = { info(id) } end
  local pret, t, arcs = {}, 0, nil
  for _ = 1, 12 do -- ponytail: 12 tours suffisent à stabiliser une boucle de quelques sorts
    arcs = {}
    for i, id in ipairs(ids) do
      local d, cd, incant, canal = unpack(infos[i])
      local part = math.max(t, pret[id] or 0)
      arcs[i] = { id = id, attente = part - t, debut = part, duree = d, recharge = cd or 0, incant = incant or 0,
        canal = canal }
      t = part + d
      pret[id] = part + (cd or 0)
    end
  end
  -- Le tour : du départ du premier sort au départ du premier sort du tour suivant (son attente comprise).
  local suivantPart = math.max(t, pret[ids[1]] or 0)
  local total = suivantPart - arcs[1].debut
  arcs[1].attente = suivantPart - t
  local zero = arcs[1].debut
  for _, a in ipairs(arcs) do a.debut = a.debut - zero end
  for i, a in ipairs(arcs) do
    local suivant = arcs[i % n + 1]
    a.fin = a.debut + a.duree + (suivant.attente or 0)
    a.ecart = total
    for k = 1, n - 1 do
      local b = arcs[(i + k - 1) % n + 1]
      if b.id == a.id then a.ecart = (b.debut - a.debut) % total; break end
    end
    a.tropTot = a.recharge > GCD and a.ecart < a.recharge - 0.001
  end
  return arcs, total
end

function db()
  CadenceDB = CadenceDB or {}
  CadenceDB.intro = CadenceDB.intro or {}
  CadenceDB.boucle = CadenceDB.boucle or {}
  CadenceDB.intro.cle, CadenceDB.boucle.cle = "intro", "boucle"
  return CadenceDB
end

-- Où l'on en est : le dernier sort joué du rho ({ liste = "intro" | "boucle", i }), i = 0 avant le premier sort.
ns.pos = { liste = "intro", i = 0 }

-- Le sort attendu après la position : la suite de l'intro, puis la boucle, qui tourne.
function ns.Suivant()
  local d, p = db(), ns.pos
  if p.liste == "intro" and p.i < #d.intro then return "intro", p.i + 1 end
  if #d.boucle == 0 then return nil end
  return "boucle", p.liste == "intro" and 1 or p.i % #d.boucle + 1
end

local function meme(e, b)
  local a = ns.Sort(e)
  if not a then return false end
  if a == b then return true end
  local na = C_Spell.GetSpellName(a)
  return na ~= nil and na == C_Spell.GetSpellName(b) -- un autre rang du même sort
end

-- Un sort lancé : s'il est l'attendu, on avance ; sinon, s'il est dans la boucle, on y saute ; sinon rien ne bouge.
-- Où en est l'aiguille, en secondes du tour (nil hors de la boucle) : elle tourne avec l'horloge et s'arrête au départ
-- prévu du sort suivant.
function ns.TempsAiguille()
  local a, total = ns.aiguille, f and f.total or 0
  if not a or total <= 0 then return nil end
  return math.min(a.t + GetTime() - a.depart, a.fin), a.t + GetTime() - a.depart >= a.fin
end

-- Un tir quand le rond est celui du tir : l'aiguille repart de l'entrée. Le Tir automatique attend la fin de l'intro ;
-- la baguette non (elle s'arrête à chaque sort : tirer, c'est en être là).
local function calerTir(id)
  if not (f and f.auto) then return end
  if id == BAGUETTE or (id == TIR and (ns.pos.liste == "boucle" or ns.pos.i >= #db().intro)) then
    ns.aiguille = { t = 0, fin = f.total, depart = GetTime() }
  end
end

function ns.Lance(id)
  local d = db()
  if id == TIR or id == BAGUETTE then
    ns.tirArrete = false
    -- Chaque vrai tir recale les tirs à venir ; pour le debug, sa place sur le rond (là où était l'aiguille).
    ns.dernierTir = GetTime()
    local tn = ns.TempsAiguille()
    if tn then
      ns.reels = ns.reels or {}
      table.insert(ns.reels, tn % f.total)
      if #ns.reels > 8 then table.remove(ns.reels, 1) end
    end
  end
  local avant = ns.pos
  local l, i = ns.Suivant()
  for _ = 1, 5 do -- une macro sans sort (que le jeu n'annonce pas) est passée : on regarde la suivante
    if not l or ns.Sort(d[l][i]) then break end
    ns.pos = { liste = l, i = i }
    l, i = ns.Suivant()
  end
  if l and meme(d[l][i], id) then ns.pos = { liste = l, i = i }
  elseif id == TIR then ns.pos = avant; calerTir(id); ns.Rafraichir(); return -- un tir de plus : seul celui de l'intro compte
  else
    ns.pos = avant
    -- Un sort présent plusieurs fois : sa prochaine place dans l'ordre du tour, après la position actuelle.
    local n, depuis = #d.boucle, avant.liste == "boucle" and avant.i or 0
    for j = 1, n do
      local k = (depuis + j - 1) % n + 1
      if meme(d.boucle[k], id) then ns.pos = { liste = "boucle", i = k }; break end
    end
  end
  -- L'aiguille se cale sur le sort de la boucle qui vient de partir (à la fin de son incantation : c'est là que le jeu
  -- l'annonce), tourne en temps réel jusqu'au bout de son arc, et y attend le sort suivant : elle suit la rotation,
  -- pas l'horloge, et ne prend jamais d'avance sur ce qu'on a joué.
  if ns.pos.liste == "boucle" and ns.pos.i > 0 then
    local arcs = ns.Calculer(d.boucle)
    local a = arcs[ns.pos.i]
    -- une canalisation est annoncée à son début
    ns.aiguille = { t = a.debut + (a.canal and 0 or a.incant), fin = a.fin, depart = GetTime() }
  end
  calerTir(id)
  ns.Rafraichir()
end

-- Le Tir automatique démarre (lancé par un tir, la Visée par exemple, ou par sa touche) : son premier tir part après
-- la visée (0,52 s mesurés le 06/12) ; le Tir automatique de l'intro, s'il est attendu, est joué.
function ns.DebutTir()
  ns.tirArrete = false
  ns.dernierTir = GetTime() + VISEE - (ns.vitesse or 0) -- le prochain tir prévu : maintenant + la visée
  local l, i = ns.Suivant()
  if l and ns.Sort(db()[l][i]) == TIR then ns.pos = { liste = l, i = i } end
  ns.Rafraichir()
end

function ns.Repartir()
  ns.pos = { liste = "intro", i = 0 }
  ns.aiguille, ns.dernierTir, ns.reels, ns.tirArrete = nil, nil, nil, false
  ns.EcrireBoutons()
  ns.Rafraichir()
end

-- Le DPS prévu de l'intro et de la boucle : les dégâts mesurés de tout ce que porte chaque partie, tirs automatiques
-- compris, divisés par sa durée (nil si elle n'en a pas), plus le DPS du familier s'il est là. manqueIntro, manqueBoucle : une mesure manque
-- (le DPS est alors « au moins »).
-- degats(id) → dégâts moyens d'un lancer, ou nil.
function ns.Prevu(d, degats)
  degats = degats or ns.Degats
  local arcs, total = ns.Calculer(d.boucle)
  local auto = total == 0 and ns.TourTir() > 0
  if auto then total = ns.TourTir() end
  local bag = aBaguette(d)
  local v = (chasseur() or auto or bag) and ns.Arme() or 0
  if bag and v == 0 then v = GCD end
  local tirs, introTirs = {}, {}
  if total > 0 and v > 0 then tirs, introTirs = ns.Tirs(d.intro, arcs, total, v, nil, bag and estBaguette or nil) end
  if auto then tirs = { 0 } end
  local manque = false
  local function deg(id)
    local x = degats(id)
    if not x then manque = true end
    return x or 0
  end
  local tir = (bag or (auto and not chasseur())) and BAGUETTE or TIR
  -- les sorts posés ; le Tir automatique et la baguette comptent par leurs tirs
  local function somme(liste)
    local s = 0
    for _, e in ipairs(liste) do
      local id = ns.Sort(e)
      if id and id ~= TIR and id ~= BAGUETTE then s = s + deg(id) end
    end
    return s
  end
  local Ti = 0
  for _, e in ipairs(d.intro) do Ti = Ti + ns.Info(e) end
  local di = somme(d.intro) + (#introTirs > 0 and #introTirs * deg(tir) or 0)
  local manqueI = manque
  manque = false
  local db_ = somme(d.boucle) + (#tirs > 0 and #tirs * deg(tir) or 0)
  local pI, pB = Ti > 0 and di / Ti or nil, total > 0 and db_ / total or nil
  -- le familier frappe de lui-même : son DPS mesuré s'ajoute aux deux parties
  if UnitExists("pet") then
    local fam = degats("familier")
    if fam then pI, pB = pI and pI + fam, pB and pB + fam end -- pas mesurable : le DPS est celui du joueur seul
  end
  return pI, pB, manqueI, manque
end

local function sec(x) return (format("%.1f", x):gsub("%.", ",")) end

-- Un DPS prévu en texte : « ≈ 85 DPS », « au moins 40 DPS » si une mesure manque, « ? DPS » sans aucune mesure ; avec
-- l'écart du dernier changement (avant : le DPS d'avant), s'il est sûr.
function ns.TexteDPS(dps, manque, avant, avantManque)
  if not dps then return "" end
  if manque and dps < 0.5 then return "|cff999999? DPS|r" end
  local t = format(manque and "au moins %d DPS" or "≈ %d DPS", math.floor(dps + 0.5))
  local e = avant and not manque and not avantManque and math.floor(dps - avant + 0.5)
  if e and e ~= 0 then t = t .. format(e > 0 and "  |cff40ff40+%d|r" or "  |cffff4040%d|r", e) end
  return t
end

-- Le DPS prévu d'avant un changement du rho, pour en montrer l'écart.
local function noterAvant() ns.avant = { ns.Prevu(db()) } end

-- En construction (hors combat), ce que le rond dit, en phrases : les sorts pas prêts quand ils reviennent, ceux dont
-- l'incantation retarde le Tir automatique. genants : { [id] = true }.
function ns.Expliquer(arcs, genants)
  if #arcs == 0 then return "" end
  local l, vu = {}, {}
  local nom = ns.Nom
  for _, a in ipairs(arcs) do
    if a.tropTot and not vu[a.id] then
      vu[a.id] = true
      l[#l + 1] = format("|cffff4040%s|r pas prêt : %s s de recharge, revient après %s s (manque %s s).",
        nom(a.id), sec(a.recharge), sec(a.ecart), sec(a.recharge - a.ecart))
    end
  end
  for id in pairs(genants) do
    l[#l + 1] = format("|cffff4040%s|r : son incantation retarde le Tir automatique.", nom(id))
  end
  local perdu = 0
  for _, a in ipairs(arcs) do
    if a.attente > 0.05 then
      perdu = perdu + a.attente
      l[#l + 1] = format("On attend %s s avant |cffffd100%s|r (sa recharge).", sec(a.attente), nom(a.id))
    end
  end
  if perdu > 0 then l[#l + 1] = format("|cffff8040Temps perdu : %s s par tour.|r", sec(perdu)) end
  if #l == 0 then return "|cff80ff80Tout est prêt à chaque tour.|r" end
  return table.concat(l, "\n")
end

-- Les sorts qui lancent le Tir automatique, appris en jeu : un sort annoncé au même instant que le départ du Tir
-- automatique (START_AUTOREPEAT_SPELL) est noté, par son nom (tous ses rangs). La Visée, vue le 06/12.
function ns.LanceTir(e)
  local id = ns.Sort(e)
  if not id then return false end
  if id == TIR then return true end
  local nom = C_Spell.GetSpellName(id)
  return nom ~= nil and CadenceDB ~= nil and CadenceDB.lanceTir ~= nil and CadenceDB.lanceTir[nom] == true
end

-- Les tirs automatiques du premier tour de la boucle, en secondes depuis l'entrée. Le premier sort du rho qui lance le
-- Tir automatique (ou le Tir automatique lui-même) donne leur cadence : le Tir automatique part quand le jeu annonce ce
-- sort (à la fin de son incantation), son premier tir après la visée. Dans l'intro, les sorts qui le suivent décalent
-- d'autant l'entrée dans la boucle. Sans lanceur, le premier tir tombe à l'entrée. ponytail: le premier tour seulement ;
-- un tour qui n'est pas un multiple de la vitesse fait glisser les tirs d'un tour à l'autre.
function ns.Tirs(intro, arcs, total, vitesse, info, lance)
  info, lance = info or ns.Info, lance or ns.LanceTir
  -- Dans l'intro : les tirs en secondes depuis le début de l'intro (dessinés le long de la jambe), puis la boucle.
  local premier, introTirs, debut, lanceur = nil, {}, 0, nil
  for _, e in ipairs(intro) do
    local d, _, incant = info(e)
    if not lanceur and lance(e) then lanceur = debut + (incant or 0) end -- annoncé à la fin de son incantation
    debut = debut + d
  end
  if lanceur then
    local t = lanceur + VISEE
    while t < debut - 0.001 do introTirs[#introTirs + 1] = t; t = t + vitesse end
    premier = t - debut
  end
  if not premier then
    for _, a in ipairs(arcs) do
      if lance(a.id) then premier = a.debut + a.incant + VISEE; break end
    end
  end
  local t, out = (premier or 0) % vitesse, {} -- les tirs se répètent : le premier du tour, même avant le lanceur
  while t < total - 0.001 do out[#out + 1] = t; t = t + vitesse end
  if #out == 0 and total > 0 then out[1] = t % total end -- un tour plus court que la vitesse : un tir quand même
  return out, introTirs
end

-- Le point du rond à l'instant t d'un tour de durée total : on part de la gauche et on monte (sens horaire).
local function point(t, total, r)
  local a = math.pi - 2 * math.pi * t / total
  return CX + (r or R) * math.cos(a), CY + (r or R) * math.sin(a)
end

local pools = {}
local function pris(nom, creer)
  local p = pools[nom] or { n = 0 }
  pools[nom] = p
  p.n = p.n + 1
  p[p.n] = p[p.n] or creer()
  p[p.n]:Show()
  return p[p.n]
end

-- Les encres du dessin (le carnet du socle) : l'incantation en ambre vif, le reste de la recharge globale en ambre pâle, les
-- tirs automatiques en bleu, ce qui cloche en rouge. Opaques : les segments d'un trait se chevauchent.
local AC = AzerothCommune
local TRACE, GRADUATION = { 0.77, 0.72, 0.70 }, { 0.62, 0.55, 0.52 } -- le rond et la jambe ; les secondes
local VIF, PALE = { 0.83, 0.58, 0.22 }, { AC.Couleur("ambre_clair") }
local BLEU, ROUGE = { AC.Couleur("bleu") }, { AC.Couleur("rouge") }

-- Un disque (carré blanc sous un masque rond).
local function rond()
  local tex = f.toile:CreateTexture(nil, "OVERLAY")
  local m = f.toile:CreateMaskTexture()
  m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  m:SetAllPoints(tex)
  tex:AddMaskTexture(m)
  return tex
end

local function point2(tex, x, y, taille, r, g, b)
  tex:SetSize(taille, taille)
  tex:ClearAllPoints()
  tex:SetPoint("CENTER", f, "TOPLEFT", x, y)
  tex:SetColorTexture(r, g, b)
end

-- Un instant écrit, en secondes depuis le début de l'intro : à droite du point (les sorts) ou à gauche, en bleu (les tirs).
local function instant(t, x, y, gauche)
  local fs = pris(gauche and "instantsTirs" or "instants", function()
    return AC.Texte(f.toile, gauche and "CarnetEtiquette" or "CarnetPetit")
  end)
  fs:ClearAllPoints()
  fs:SetPoint(gauche and "RIGHT" or "LEFT", f, "TOPLEFT", x, y)
  fs:SetText(gauche and sec(t) or (sec(t) .. " s"))
  if gauche then fs:SetTextColor(AC.Couleur("ardoise")) end
end

-- Le bouton d'un sort posé, invisible sur son icône : clic = le lancer, clic droit = le retirer (hors combat), et la vraie
-- bulle du sort. Le jeu fige ces boutons en combat : enfants de f et ancrés à f, jamais à la toile, qui se redessine, et
-- rangés hors des pools ; posés hors combat seulement.
local clics = { n = 0 }
local function clic(liste, i, x, y, a)
  if InCombatLockdown() then return end
  clics.n = clics.n + 1
  local b = clics[clics.n]
  if not b then
    b = CreateFrame("Button", nil, f, "SecureActionButtonTemplate")
    clics[clics.n] = b
    b:SetSize(28, 28)
    b:SetFrameLevel(f.toile:GetFrameLevel() + 3) -- au-dessus des icônes, sous les encres
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("useOnKeyDown", GetCVarBool("ActionButtonUseKeyDown"))
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("PostClick", function(self, bouton, bas)
      if bouton ~= "RightButton" or bas or InCombatLockdown() then return end
      noterAvant()
      table.remove(self.liste, self.i)
      ns.Repartir()
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      local sort = ns.Sort(self.id)
      if sort then GameTooltip:SetSpellByID(sort) else GameTooltip:SetText(ns.Nom(self.id)) end
      if type(self.id) == "string" then GameTooltip:AddLine("Macro : " .. ns.Nom(self.id), 0.6, 0.8, 1) end
      local a = self.arc
      if a then
        GameTooltip:AddLine(format("Dans le tour : %s s", sec(a.duree)), 1, 1, 1)
        if a.recharge > GCD then
          GameTooltip:AddLine(format("Recharge %s s, revient après %s s", sec(a.recharge), sec(a.ecart)),
            a.tropTot and 1 or 0.6, a.tropTot and 0.2 or 1, a.tropTot and 0.2 or 0.6)
        end
      end
      if not InCombatLockdown() then -- ce que son retrait ferait gagner ou perdre au DPS prévu
        local d = db()
        local sans = { intro = { unpack(d.intro) }, boucle = { unpack(d.boucle) } }
        table.remove(sans[self.liste.cle], self.i)
        local intro = self.liste.cle == "intro"
        local p0, p1 = { ns.Prevu(d) }, { ns.Prevu(sans) }
        local k = intro and 1 or 2
        local a, b = p0[k], p1[k]
        if a and b and not p0[k + 2] and not p1[k + 2] and math.abs(b - a) >= 0.5 then
          GameTooltip:AddLine(format("Le retirer : %s%d DPS (%s)", b > a and "+" or "", math.floor(b - a + 0.5),
            intro and "intro" or "boucle"),
            b > a and 0.25 or 1, b > a and 1 or 0.25, 0.25)
        elseif ns.Sort(self.id) and not ns.Degats(ns.Sort(self.id)) and ns.Sort(self.id) ~= TIR then
          GameTooltip:AddLine("Dégâts pas encore mesurés : lance-le en combat", 0.6, 0.6, 0.6)
        end
      end
      if ns.LanceTir(self.id) and ns.Sort(self.id) ~= TIR then
        GameTooltip:AddLine("Lance le Tir automatique", 0.6, 0.85, 1)
      end
      GameTooltip:AddLine(InCombatLockdown() and "Clic : lancer" or "Clic : lancer. Clic droit : retirer", 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnReceiveDrag", function(self) ns.Deposer(self.liste, self.i) end)
  end
  b.liste, b.i, b.id, b.arc = liste, i, liste[i], a
  local m = macro(b.id)
  local tir = b.id == TIR or b.id == BAGUETTE -- « ! » : un second clic ne l'arrête pas
  b:SetAttribute("type1", (m or tir) and "macro" or "spell")
  b:SetAttribute("macro1", m)
  b:SetAttribute("macrotext1", tir and "/cast !" .. ns.Nom(b.id) or nil)
  b:SetAttribute("spell1", not m and not tir and b.id or nil)
  b:ClearAllPoints()
  b:SetPoint("CENTER", f, "TOPLEFT", x, y)
  b:Show()
end

-- Un sort posé : son icône, sa recharge, sa durée dessous, et son bouton.
local function icone(liste, i, x, y, a)
  local b = pris("icones", function()
    local b = CreateFrame("Button", nil, f.toile)
    b:SetSize(28, 28)
    b.tex = AC.Icone(b, 28)
    b.tex:SetAllPoints()
    b.bord = AC.Signe(b, "icone", 32, "rouge", "BACKGROUND")
    b.bord:SetPoint("CENTER")
    b.etat = AC.Signe(b, "icone", 38, "ambre", "BACKGROUND") -- ambre : le sort joué ; prune : le suivant
    b.etat:SetDrawLayer("BACKGROUND", -1)
    b.etat:SetPoint("CENTER")
    b.duree = AC.Texte(b, "CarnetEtiquette")
    b.duree:SetTextColor(AC.Couleur("encre"))
    b.duree:SetPoint("TOP", b, "BOTTOM", 0, -1)
    b:EnableMouse(false) -- un dessin : la souris est à son bouton (clic)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:SetSwipeTexture("Interface\\AddOns\\AzerothCommune\\media\\icone") -- arrondie comme l'icône
    b.cd:SetSwipeColor(0, 0, 0, 0.7)
    return b
  end)
  b.id = liste[i]
  ns.MontrerRecharge(b.cd, ns.Sort(b.id))
  clic(liste, i, x, y, a)
  b.tex:SetTexture(ns.Icone(liste[i]))
  b.duree:SetText(a and sec(a.duree) or "")
  b.bord:SetShown(a and a.tropTot and not ns.enCombat or false)
  local l, k = ns.Suivant()
  local fait = ns.pos.liste == liste.cle and ns.pos.i == i
  local suivant = l == liste.cle and k == i
  b.etat:SetShown(fait or suivant)
  if fait then b.etat:SetVertexColor(unpack(VIF)) else b.etat:SetVertexColor(AC.Couleur("prune")) end
  b:ClearAllPoints()
  b:SetPoint("CENTER", f, "TOPLEFT", x, y)
end

-- Une encre : un petit carré « + », entre deux sorts, où glisser un sort ou une macro, inséré à la place pos de la liste (en construction).
local function encre(liste, pos, x, y)
  local b = pris("encres", function()
    local b = CreateFrame("Button", nil, f.toile)
    b:SetSize(14, 14)
    b:SetFrameLevel(f.toile:GetFrameLevel() + 5) -- au-dessus des icônes serrées
    AC.Signe(b, "case", 18, "carte", "BACKGROUND"):SetPoint("CENTER")
    AC.Signe(b, "case-bord", 18, "taupe", "ARTWORK"):SetPoint("CENTER")
    -- le + : deux traits
    for _, t in ipairs({ { 8, 2 }, { 2, 8 } }) do
      local l = b:CreateTexture(nil, "OVERLAY")
      l:SetSize(t[1], t[2])
      l:SetPoint("CENTER")
      l:SetColorTexture(AC.Couleur("prune"))
    end
    AC.Signe(b, "case", 18, "rose", "HIGHLIGHT"):SetPoint("CENTER")
    b:SetScript("OnReceiveDrag", function(self) ns.Deposer(self.liste, self.pos) end)
    b:SetScript("OnClick", function(self) ns.Deposer(self.liste, self.pos) end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Glisser ici un sort ou une macro")
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
  end)
  b.liste, b.pos = liste, pos
  b:ClearAllPoints()
  b:SetPoint("CENTER", f, "TOPLEFT", x, y)
end

-- Ce que tient le curseur, en entrée du rho : un sort (grimoire, barre) ou une macro, sauf une séquence
-- (/castsequence : elle change de sort à chaque appui, le rho ne saurait pas lequel attendre).
local function tenu()
  local type_, a, _, d = GetCursorInfo()
  if type_ == "spell" then return d or a end
  if type_ ~= "macro" then return nil end
  local nom, _, corps = GetMacroInfo(a)
  if not nom then return nil end
  if corps and corps:lower():find("/castsequence", 1, true) then
    UIErrorsFrame:AddMessage("Cadence : une macro en séquence ne va pas dans le rho.", 1, 0.3, 0.3)
    return nil
  end
  return "m:" .. nom
end

-- L'entrée tenue au curseur, ajoutée à la liste (à la place avant, sinon au bout).
function ns.Deposer(liste, avant)
  if InCombatLockdown() then return end -- les boutons sont figés : le dessin ne les suivrait plus
  local id = tenu()
  if not id then return end
  ClearCursor()
  noterAvant()
  table.insert(liste, avant or #liste + 1, id)
  ns.Repartir()
end

-- Les recharges en cours, sur les icônes.
function ns.Recharges()
  if not f or not f:IsShown() then return end
  for i = 1, pools.icones and pools.icones.n or 0 do
    local b = pools.icones[i]
    ns.MontrerRecharge(b.cd, ns.Sort(b.id))
  end
end

function ns.Rafraichir()
  if not f or not f:IsShown() then return end
  for _, p in pairs(pools) do for i = 1, #p do p[i]:Hide() end p.n = 0 end
  if not InCombatLockdown() then
    for i = 1, #clics do clics[i]:Hide() end
    clics.n = 0
  end
  local d = db()
  local arcs, total = ns.Calculer(d.boucle)
  f.auto = total == 0 and ns.TourTir() > 0
  if f.auto then total = ns.TourTir() end
  f.total = total

  local T = math.max(total, 1)
  local pas = T / 360 -- un segment par degré du rond
  local function plein(t, u, t1) return math.min(u + pas * 0.6, t1) end -- chevauche le suivant : pas de joint visible
  -- Une courbe le long du rond (rayon), de t0 à t1, en petits segments jointifs ; couleur(t) → r, g, b[, a] ;
  -- tirets = un segment sur deux (l'attente).
  local function trait(nom, t0, t1, tirets, rayon, epaisseur, couleur)
    local i, t = 0, t0
    while t < t1 - 0.0001 do
      local u = math.min(t + pas, t1)
      i = i + 1
      if not tirets or math.floor(i / 4) % 2 == 0 then -- tirets de 4°
        local x0, y0 = point(t % T, T, rayon)
        local x1, y1 = point(plein(t, u, t1) % T, T, rayon)
        local l = pris(nom, function() return f.toile:CreateLine(nil, nom == "fond" and "BACKGROUND" or "ARTWORK") end)
        l:SetStartPoint("TOPLEFT", f, x0, y0)
        l:SetEndPoint("TOPLEFT", f, x1, y1)
        l:SetThickness(epaisseur)
        l:SetColorTexture(couleur((t + u) / 2))
      end
      t = u
    end
  end
  local function chevauche(a1, a2, b1, b2)
    for _, k in ipairs({ -T, 0, T }) do if a1 < b2 + k and b1 + k < a2 then return true end end
  end

  -- Le rond de base, pâle comme la jambe, toujours là, même vide.
  trait("fond", 0, T, false, R, 3, function() return unpack(TRACE) end)

  -- Une graduation par seconde du tour, à l'intérieur du rond.
  for t = 1, math.ceil(total) - 1 do
    local x0, y0 = point(t, T, R - 3)
    local x1, y1 = point(t, T, R - 10)
    local l = pris("secondes", function() return f.toile:CreateLine(nil, "BACKGROUND") end)
    l:SetStartPoint("TOPLEFT", f, x0, y0)
    l:SetEndPoint("TOPLEFT", f, x1, y1)
    l:SetThickness(2)
    l:SetColorTexture(unpack(GRADUATION))
  end

  -- Le rond : chaque sort part au début de son arc (le premier pile à l'entrée, en haut de la jambe) ; l'arc est son
  -- incantation en ambre vif, puis le reste de la recharge globale en ambre pâle ; rouge s'il revient trop tôt.
  for _, a in ipairs(arcs) do
    local fin = a.debut + a.duree - (#arcs > 1 and pas * 2 or 0) -- une petite coupure entre deux arcs
    trait("points", a.debut, fin, false, R, 4, function(t)
      if a.tropTot and not ns.enCombat then return unpack(ROUGE) end
      return unpack(t < a.debut + a.incant and VIF or PALE)
    end)
  end
  -- L'attente (temps perdu à attendre une recharge) : un tiret gris fin juste avant le sort attendu.
  for _, a in ipairs(arcs) do
    if a.attente > 0.05 then
      trait("attentes", a.debut - a.attente + pas, a.debut - pas, true, R, 2, function() return AC.Couleur("taupe") end)
    end
  end
  for i, a in ipairs(arcs) do
    local x, y = point(a.debut, T)
    icone(d.boucle, i, x, y, a)
  end
  -- Les encres de la boucle, en construction : entre deux sorts, à mi-chemin sur le rond.
  if not ns.enCombat then
    if #arcs == 0 then encre(d.boucle, 1, CX, CY + R) end
    for i, a in ipairs(arcs) do
      local suivant = i < #arcs and arcs[i + 1].debut or total
      local x, y = point(((a.debut + suivant) / 2) % T, T)
      encre(d.boucle, i + 1, x, y)
    end
  end

  -- Les recharges, à l'intérieur, un anneau par sort qui en a une : du lancer jusqu'à la fin de sa recharge ; rouge là
  -- où elle déborde sur le retour du sort dans le tour.
  local k = 0
  for _, a in ipairs(arcs) do
    if a.recharge > GCD and k < 4 and not ns.enCombat then
      k = k + 1
      trait("recharges", a.debut, a.debut + math.min(a.recharge, 2 * T), false, R - 18 - 7 * (k - 1), 2, function(t)
        return AC.Couleur(t - a.debut >= a.ecart and "rouge" or "mauve") -- mauve : le bleu est aux tirs automatiques
      end)
    end
  end

  -- Le Tir automatique, à l'extérieur : un point par tir (la vitesse de l'arme à distance), précédé de sa visée (0,5 s
  -- immobile) ; la visée en rouge si une incantation la chevauche (le tir part en retard).
  local genants = {}
  ns.introTirs = nil
  -- La baguette se dessine comme l'arc (0,5 s immobile avant chaque tir), si elle est dans le rho.
  local baguette = aBaguette(d)
  local vitesse = (chasseur() or f.auto or baguette) and ns.Arme() or 0
  if baguette and vitesse == 0 then vitesse = GCD end -- ponytail: vitesse inconnue, 1,5 s
  ns.vitesse = vitesse
  -- En combat, après un premier vrai tir, les tirs à venir sont dessinés par l'aiguille (recalés sur le dernier tir).
  if total > 0 and vitesse > 0 and not (ns.enCombat and (ns.dernierTir or ns.tirArrete)) then
    local tirs, introTirs = ns.Tirs(d.intro, arcs, total, vitesse, nil, baguette and estBaguette or nil)
    ns.introTirs = introTirs
    if f.auto then tirs = { 0 } end -- le tour est le tir : il part à l'entrée
    for _, t in ipairs(tirs) do
      local gene = false
      for _, a in ipairs(arcs) do
        if a.incant > 0 and chevauche(t - VISEE, t, a.debut, a.debut + a.incant) then gene = true; genants[a.id] = true end
      end
      local r, g, b = unpack(gene and not ns.enCombat and ROUGE or BLEU)
      trait("visees", t - VISEE, t, false, R + 18, 6, function() return r, g, b, 0.4 end) -- la visée : une zone pâle
      local x, y = point(t % T, T, R + 18)
      point2(pris("tirs", rond), x, y, 10, r, g, b)
    end
  end

  -- Debug : les vrais tirs du combat, petits disques prune à l'extérieur, là où était l'aiguille quand ils sont partis.
  for _, t in ipairs(ns.reels or {}) do
    local x, y = point(t, T, R + 30)
    point2(pris("reels", rond), x, y, 5, AC.Couleur("prune"))
  end

  -- La jambe : l'intro, lue de bas en haut, à l'échelle du temps comme le rond (la même, sauf si elle ne tient pas : on la
  -- resserre). Chaque sort part au bas de son segment ; le segment est son incantation en ambre vif, puis le reste de la
  -- recharge globale en ambre pâle ; le dernier mène à l'entrée du rond.
  local n = #d.intro
  local debuts, durees, incants, Ti = {}, {}, {}, 0
  for i, e in ipairs(d.intro) do
    local du, _, inc = ns.Info(e)
    debuts[i], durees[i], incants[i] = Ti, du, inc or 0
    Ti = Ti + du
  end
  local echelle = math.min(2 * math.pi * R / T, Ti > 0 and JAMBE / Ti or math.huge)
  local bas = n > 0 and CY - Ti * echelle or CY - 60
  local function y(t) return bas + t * echelle end
  f.jambe:SetPoint("TOP", f, "TOPLEFT", CX - R, CY)
  f.jambe:SetPoint("BOTTOM", f, "TOPLEFT", CX - R, bas)
  local empiles, dernierY, xs = 0, nil, {}
  for i = 1, n do
    if durees[i] > 0 then
      local function seg(t0, t1, encre)
        if t1 - t0 < 0.01 then return end
        local l = pris("segments", function() return f.toile:CreateLine(nil, "ARTWORK") end)
        l:SetStartPoint("TOPLEFT", f, CX - R, y(t0) + 1)
        l:SetEndPoint("TOPLEFT", f, CX - R, y(t1) - 1)
        l:SetThickness(4)
        l:SetColorTexture(unpack(encre))
      end
      seg(debuts[i], debuts[i] + incants[i], VIF)
      seg(debuts[i] + incants[i], debuts[i] + durees[i], PALE)
    end
    -- deux sorts au même instant (une macro sans temps) : côte à côte, vers la gauche
    local yi = y(debuts[i])
    empiles = (dernierY and math.abs(yi - dernierY) < 1) and empiles + 1 or 0
    dernierY = yi
    xs[i] = CX - R - 30 * empiles
    icone(d.intro, i, xs[i], yi)
    if empiles == 0 then instant(debuts[i], CX - R + 22, yi) end
  end
  if Ti > 0 then instant(Ti, CX - R + 22, CY) end -- l'entrée dans la boucle
  -- Les tirs de l'intro, à gauche de la jambe, à leur instant ; chacun précédé de sa visée (immobile).
  for _, t in ipairs(ns.introTirs or {}) do
    local l = pris("viseesIntro", function() return f.toile:CreateLine(nil, "ARTWORK") end)
    l:SetStartPoint("TOPLEFT", f, CX - R - 20, y(math.max(t - VISEE, 0)))
    l:SetEndPoint("TOPLEFT", f, CX - R - 20, y(t))
    l:SetThickness(6)
    l:SetColorTexture(AC.Couleur("bleu", 0.4))
    point2(pris("tirs", rond), CX - R - 20, y(t), 10, unpack(BLEU))
    instant(t, CX - R - 27, y(t), true)
  end
  -- Les encres de l'intro, en construction, sur la jambe : sous le premier sort, entre deux sorts, et avant l'entrée.
  if not ns.enCombat then
    if n == 0 then encre(d.intro, 1, CX - R, CY - 30) else encre(d.intro, 1, CX - R, bas - 26) end
    for i = 1, n do
      local y0, y1 = y(debuts[i]), i < n and y(debuts[i + 1]) or CY
      if y1 - y0 > 1 then encre(d.intro, i + 1, CX - R, (y0 + y1) / 2)
      elseif i < n then encre(d.intro, i + 1, xs[i + 1] + 15, y0 + 22) -- deux sorts côte à côte (macro sans temps)
      else encre(d.intro, i + 1, CX - R + 26, CY - 16) end
    end
  end
  f.entree:SetPoint("CENTER", f, "TOPLEFT", CX - R, CY)

  f.explication:SetShown(not ns.enCombat)
  local refus = ns.ExpliquerBoutons()
  f.explication:SetText(ns.Expliquer(arcs, genants) .. (refus ~= "" and "\n" .. refus or ""))
  if not InCombatLockdown() then
    f.intro:ClearAllPoints()
    f.intro:SetPoint("CENTER", f, "TOPLEFT", CX - R, bas - 58)
  end
  f.centre:SetText(total > 0 and (sec(total) .. " s") or "")
  local pI, pB, mI, mB = ns.Prevu(d)
  local av = ns.avant or {}
  f.dpsBoucle:SetText(not ns.enCombat and ns.TexteDPS(pB, mB, av[2], av[4]) or "")
  f.dpsIntro:SetText(not ns.enCombat and ns.TexteDPS(pI, mI, av[1], av[3]) or "")
  f.aide:SetText(#arcs > 0 and not f.auto and "par tour"
    or (f.auto and "par tir\n" or "") .. "Glisse un sort\nou une macro ici")
  f.aideIntro:SetShown(n == 0)
end

-- La fenêtre, créée au chargement même si elle reste fermée : elle porte les boutons, dont les touches marchent toujours.
local function creer()
  f = AzerothCommune.Fenetre("CadenceFrame", "Cadence", 300, 480, { redimensionnable = false })
  -- Échap ne la ferme pas (elle reste ouverte en jouant) ; elle se rouvre au chargement si on l'avait laissée ouverte.
  tDeleteItem(UISpecialFrames, "CadenceFrame")
  f.CloseButton:HookScript("OnClick", function() db().ouvert = false end)
  -- La toile, au-dessus du fond intérieur du cadre (qui cachait les traits) ; elle laisse passer la souris aux zones.
  f.toile = CreateFrame("Frame", nil, f)
  f.toile:SetAllPoints()
  f.toile:SetFrameLevel(f:GetFrameLevel() + 10)
  f.jambe = f.toile:CreateTexture(nil, "BACKGROUND")
  f.jambe:SetWidth(3)
  f.jambe:SetColorTexture(unpack(TRACE))
  f.entree = rond()
  f.entree:SetSize(8, 8)
  f.entree:SetColorTexture(AC.Couleur("prune"))
  -- L'aiguille : un trait du centre au rond, et un point au bout ; elle tourne tant que la boucle est en cours.
  f.aiguille = f.toile:CreateLine(nil, "ARTWORK") -- sous la durée du tour
  f.aiguille:SetThickness(2)
  f.bout = rond()
  f.bout:SetSize(9, 9)
  f.bout:SetColorTexture(AC.Couleur("prune"))
  f.predits = {}
  local function predit(i)
    if not f.predits[i] then
      f.predits[i] = rond()
      f.predits[i]:SetSize(10, 10)
      f.predits[i]:SetColorTexture(unpack(BLEU))
    end
    return f.predits[i]
  end
  f.toile:SetScript("OnUpdate", function()
    local total = f.total or 0
    local tn, attend = ns.TempsAiguille()
    f.aiguille:SetShown(tn ~= nil)
    f.bout:SetShown(tn ~= nil)
    local n = 0
    if tn then
      -- au bout de l'arc : le sort suivant est en retard, l'aiguille passe à l'ambre
      if attend then f.aiguille:SetColorTexture(unpack(VIF)) else f.aiguille:SetColorTexture(AC.Couleur("prune", 0.75)) end
      local x, y = point(tn % total, total, R - 6)
      f.aiguille:SetStartPoint("TOPLEFT", f, CX, CY)
      f.aiguille:SetEndPoint("TOPLEFT", f, x, y)
      f.bout:SetPoint("CENTER", f, "TOPLEFT", x, y)
      -- Les tirs à venir, recalés sur le dernier vrai tir, placés devant l'aiguille selon le temps qu'il leur reste :
      -- quand l'aiguille attend un sort, ils glissent vers elle.
      local v, now = ns.vitesse, GetTime()
      if ns.dernierTir and not ns.tirArrete and v and v > 0 then
        local s = ns.dernierTir + v
        while s < now do s = s + v end
        while s - now < total and n < 6 do
          n = n + 1
          local px, py = point((tn + s - now) % total, total, R + 18)
          local d = predit(n)
          d:ClearAllPoints()
          d:SetPoint("CENTER", f, "TOPLEFT", px, py)
          d:Show()
          s = s + v
        end
      end
    end
    for i = n + 1, #f.predits do f.predits[i]:Hide() end
  end)
  -- L'explication, en construction seulement : à droite de la jambe, sous le rond.
  f.explication = AC.Texte(f.toile)
  f.explication:SetPoint("TOPLEFT", f, "TOPLEFT", CX - R + 62, CY - R - 34)
  f.explication:SetWidth(2 * R - 12)
  f.explication:SetJustifyH("LEFT")
  f.explication:SetSpacing(2)
  f.centre = AC.Texte(f.toile, "CarnetTitre")
  f.centre:SetPoint("CENTER", f, "TOPLEFT", CX, CY - 22) -- sous le bouton de la boucle
  f.aide = AC.Texte(f.toile, "CarnetMentionPetite")
  f.aide:SetPoint("TOP", f.centre, "BOTTOM", 0, -2)
  f.dpsBoucle = AC.Texte(f.toile)
  f.dpsBoucle:SetPoint("TOP", f.aide, "BOTTOM", 0, -2)
  f.aideIntro = AC.Texte(f.toile, "CarnetMentionPetite")
  f.aideIntro:SetPoint("LEFT", f, "TOPLEFT", CX - R + 10, CY - JAMBE + 10)
  f.aideIntro:SetText("Intro : glisse un sort\nou une macro sur la jambe")
  f.aideIntro:SetJustifyH("LEFT")
  -- Les zones où l'on dépose : le rond (la boucle) et une bande le long de la jambe (l'intro).
  local function zone(liste, ...)
    local z = CreateFrame("Button", nil, f)
    z:SetPoint(...)
    z:SetScript("OnReceiveDrag", function() ns.Deposer(db()[liste]) end)
    z:SetScript("OnClick", function() ns.Deposer(db()[liste]) end)
    return z
  end
  zone("boucle", "TOPLEFT", f, "TOPLEFT", CX - R - 20, CY + R + 20):SetSize(2 * R + 40, 2 * R + 40)
  zone("intro", "TOPLEFT", f, "TOPLEFT", CX - R - 20, CY - R - 20):SetSize(40, JAMBE - R + 10)
  f:HookScript("OnShow", ns.Rafraichir)
  ns.CreerBoutons(f)
  f.boucle:SetPoint("CENTER", f, "TOPLEFT", CX, CY + 12)
  f.dpsIntro = AC.Texte(f.toile)
  f.dpsIntro:SetPoint("LEFT", f.intro, "RIGHT", 8, 0)
  ns.EcrireBoutons()
end

local function ouvrir()
  if InCombatLockdown() then -- elle porte des boutons de sorts : le jeu la fige en combat
    UIErrorsFrame:AddMessage("Cadence : pas en combat.", 1, 0.3, 0.3)
    return
  end
  if not f then creer() end
  f:SetShown(not f:IsShown())
  db().ouvert = f:IsShown()
  ns.Rafraichir()
end
ns.Ouvrir = ouvrir

-- Les sorts joués font avancer le rho ; la sortie de combat le remet au début (Tir automatique ignoré : il n'est pas
-- dans le rho, et un sort qui n'y est pas ne bouge rien).
local ev = CreateFrame("Frame")
ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("STOP_AUTOREPEAT_SPELL")
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:RegisterEvent("START_AUTOREPEAT_SPELL")
ev:RegisterUnitEvent("UNIT_PET", "player")
ev:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
ev:SetScript("OnEvent", function(_, e, _, _, id)
  if e == "PLAYER_LOGIN" then
    if not chasseur() then db().lanceTir = nil end -- appris à tort avec la baguette
    local m = db().familier
    if m and m.total == 0 then db().familier = nil end -- mesuré à 0 par le journal de combat, interdit par le jeu
    if not InCombatLockdown() then
      db()
      if not f then creer() end
      if db().ouvert then f:Show() end
    end
  elseif e == "PLAYER_EQUIPMENT_CHANGED" or e == "PLAYER_ENTERING_WORLD" or e == "UNIT_PET" then
    ns.Rafraichir() -- la vitesse de l'arme ; le familier (son DPS)
  elseif e == "START_AUTOREPEAT_SPELL" then
    local s = ns.dernierSort
    if chasseur() and s and GetTime() - s.t < 0.1 and s.id ~= TIR then
      local nom = C_Spell.GetSpellName(s.id)
      if nom then db().lanceTir = db().lanceTir or {}; db().lanceTir[nom] = true end
    end
    ns.DebutTir()
  elseif e == "STOP_AUTOREPEAT_SPELL" then ns.tirArrete = true; ns.Rafraichir() -- plus de tir à venir
  elseif e == "SPELL_UPDATE_COOLDOWN" then ns.Recharges()
  elseif e == "UNIT_SPELLCAST_CHANNEL_START" then ns.NoterCanal()
  elseif e == "PLAYER_REGEN_DISABLED" then
    ns.enCombat = true
    -- les lancers du combat : le sort qui l'engage est annoncé juste avant
    local s = ns.dernierSort
    ns.lancers = (s and GetTime() - s.t < 1) and { [s.id] = 1 } or {}
    ns.Rafraichir() -- la vue de combat, épurée
  elseif e == "PLAYER_REGEN_ENABLED" then
    ns.enCombat = false
    ns.Repartir()
    C_Timer.After(1, function() ns.Mesurer(ns.LireCompteur()) end) -- le compteur du jeu, plus secret hors combat
  else
    ns.dernierSort = { id = id, t = GetTime() }
    if ns.enCombat then ns.Compter(id) end
    ns.Lance(id)
  end
end)

SLASH_CADENCE1 = "/cadence"
SlashCmdList.CADENCE = ouvrir
