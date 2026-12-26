-- Tests de Cadence dans wow-ui-sim (tools/sim.sh test Cadence).
local function info(t) return function(id) return t[id][1], t[id][2] end end
local SORTS = { [1] = { 1.5, 6 }, [2] = { 2.5, 0 }, [3] = { 1.5, 0 } }

test("Calculer : durée du tour, attente d'une recharge comptée dans le tour, retour d'un sort", function()
    local arcs, total = Cadence.Calculer({ 3, 2 }, info(SORTS))
    assertEquals(4, total) -- pas de recharge : la somme
    arcs, total = Cadence.Calculer({ 1, 2 }, info(SORTS))
    assertEquals(6, total) -- le 1 (6 s de recharge) fixe le tour
    assertEquals(0, arcs[1].debut)
    assertEquals(1.5, arcs[2].debut)
    assertEquals(2, arcs[1].attente) -- 6 - (1,5 + 2,5), attendus avant le 1
    assertEquals(6, arcs[2].fin) -- l'aiguille attend jusque-là
    assertTrue(not arcs[1].tropTot)
    arcs, total = Cadence.Calculer({ 1, 2, 3, 2 }, info(SORTS))
    assertEquals(8, total)
    assertEquals(4, arcs[2].ecart) -- le 2 revient au 4e arc
end)

test("/cadence : la fenêtre montre le rho, une icône par sort, la durée du tour au centre", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044, 1978 } }
    SlashCmdList.CADENCE("")
    assertTrue(CadenceFrame:IsShown())
    local n = 0
    for _, c in ipairs({ CadenceFrame.toile:GetChildren() }) do if c.id and c:IsShown() then n = n + 1 end end
    assertEquals(3, n)
end)

test("Lance : l'intro puis la boucle qui tourne ; un sort de la boucle hors ordre y saute ; un autre ne bouge rien", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044, 1978, 2643 } }
    Cadence.Repartir()
    Cadence.Lance(1130)
    assertEquals("intro", Cadence.pos.liste)
    Cadence.Lance(3044); Cadence.Lance(1978); Cadence.Lance(2643)
    assertEquals(3, Cadence.pos.i)
    assertEquals(1, select(2, Cadence.Suivant())) -- la boucle repart
    Cadence.Lance(1978)
    assertEquals(2, Cadence.pos.i) -- saut
    Cadence.Lance(99999)
    assertEquals(2, Cadence.pos.i)
    Cadence.Repartir()
    assertEquals("intro", (Cadence.Suivant()))
end)

test("Aiguille : calée sur le sort de la boucle lancé (fin de son incantation), absente avant la boucle et après Repartir", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044, 1978 } }
    Cadence.Repartir()
    Cadence.Lance(1130)
    assertEquals(nil, Cadence.aiguille)
    Cadence.Lance(1978)
    assertEquals(1.5, Cadence.aiguille.t) -- 2e arc, sort instantané dans le simulateur
    Cadence.Repartir()
    assertEquals(nil, Cadence.aiguille)
end)

test("Échap ne ferme pas Cadence", function()
    if CadenceFrame and CadenceFrame:IsShown() then SlashCmdList.CADENCE("") end
    SlashCmdList.CADENCE("")
    for _, n in ipairs(UISpecialFrames) do assertTrue(n ~= "CadenceFrame", "dans UISpecialFrames") end
    assertTrue(CadenceDB.ouvert)
end)

test("Expliquer : sort pas prêt, incantation qui retarde le Tir automatique, ou tout est prêt", function()
    local info = function(id) local t = { [1] = { 1.5, 6, 0 }, [2] = { 1.7, 6, 1.7 }, [3] = { 1.5, 0, 0 } } return unpack(t[id]) end
    local arcs = Cadence.Calculer({ 1, 3, 2 }, info)
    local txt = Cadence.Expliquer(arcs, { [2] = true })
    assertTrue(txt:find("On attend 1,3 s") ~= nil, txt)
    assertTrue(txt:find("Temps perdu : 1,3 s") ~= nil, txt)
    assertTrue(txt:find("retarde le Tir automatique") ~= nil, txt)
    assertTrue(Cadence.Expliquer(Cadence.Calculer({ 3 }, info), {}):find("Tout est prêt") ~= nil)
end)

-- Les macros du joueur, simulées : { nom = { sort = id ou nil, corps = "..." } }.
local function avecMacros(m, fn)
    local g = { GetMacroIndexByName, GetMacroSpell, GetMacroInfo, GetCursorInfo, ClearCursor }
    local noms = {}
    for nom in pairs(m) do noms[#noms + 1] = nom end
    GetMacroIndexByName = function(nom) for i, n in ipairs(noms) do if n == nom then return i end end return 0 end
    GetMacroSpell = function(i) return m[noms[i]].sort end
    GetMacroInfo = function(x) local nom = type(x) == "number" and noms[x] or x return nom, 136243, m[nom].corps end
    ClearCursor = function() end
    local ok, err = pcall(fn, function(nom) GetCursorInfo = function() return "macro", GetMacroIndexByName(nom) end end)
    GetMacroIndexByName, GetMacroSpell, GetMacroInfo, GetCursorInfo, ClearCursor = unpack(g)
    assert(ok, err)
end

test("Macros : sans sort, pas de temps et passée par le suivi ; avec sort, elle vaut ce sort ; une séquence est refusée", function()
    avecMacros({ Engage = { corps = "/tar\n/petattack" }, Tir = { sort = 3044, corps = "/cast Tir" },
                 Seq = { corps = "/castsequence a, b" } }, function(tenir)
        assertEquals(0, (Cadence.Info("m:Engage")))
        assertEquals(3044, Cadence.Sort("m:Tir"))
        CadenceDB = { intro = { "m:Engage", 5116 }, boucle = { "m:Tir" } }
        Cadence.Repartir()
        Cadence.Lance(5116)
        assertEquals(2, Cadence.pos.i) -- l'Engage est passé
        Cadence.Lance(3044)
        assertEquals("boucle", Cadence.pos.liste)
        tenir("Seq"); Cadence.Deposer(CadenceDB.boucle)
        assertEquals(1, #CadenceDB.boucle)
        tenir("Engage"); Cadence.Deposer(CadenceDB.boucle, 1)
        assertEquals("m:Engage", CadenceDB.boucle[1])
    end)
end)

test("Tirs : sans lanceur, le premier à l'entrée ; un lanceur dans l'intro ou la boucle cale les tirs", function()
    local info = function(e) if e == 75 then return 0, 0, 0 end if e == 19434 then return 1.7, 6, 1.7 end return 1.5, 0, 0 end
    local lance = function(e) return e == 75 or e == 19434 end
    local t = Cadence.Tirs({}, {}, 6, 2.5, info, lance)
    assertEquals(3, #t); assertEquals(0, t[1]); assertEquals(5, t[3])
    t = Cadence.Tirs({ 75, 5116 }, {}, 6, 2.5, info, lance) -- premier tir à 0,5 - 1,5 = -1 → 1,5 dans la boucle
    assertEquals(1.5, t[1]); assertEquals(4, t[2]); assertEquals(2, #t)
    local intro
    t, intro = Cadence.Tirs({ 19434, 5116, 3044 }, {}, 6, 2.5, info, lance) -- Visée annoncée à 1,7 : tirs à 2,2, 4,7
    assertEquals(1, #intro); assertTrue(math.abs(intro[1] - 2.2) < 0.001, intro[1]) -- l'intro dure 4,7 s
    assertTrue(math.abs(t[1]) < 0.001 and math.abs(t[2] - 2.5) < 0.001, t[1]) -- le 2e tir pile à l'entrée, puis 2,5, 5
    t = Cadence.Tirs({}, { { id = 3044, debut = 0, incant = 0 }, { id = 19434, debut = 1.5, incant = 1.7 } }, 6, 2.5, info, lance)
    assertTrue(math.abs(t[1] - 1.2) < 0.001, t[1]) -- 1,5 + 1,7 + 0,5 = 3,7, moins un tir : 1,2
    assertEquals(0, (Cadence.Info(75)))
end)

test("LanceTir : appris par le départ du Tir automatique au même instant qu'un sort", function()
    CadenceDB = { intro = {}, boucle = {} }
    local nom = C_Spell.GetSpellName(19434)
    if not nom then return end -- le simulateur ne connaît pas le sort
    assertTrue(not Cadence.LanceTir(19434))
    CadenceDB.lanceTir = { [nom] = true }
    assertTrue(Cadence.LanceTir(19434))
end)

test("Combat : un vrai tir recale les tirs à venir et laisse sa marque là où était l'aiguille ; Repartir efface", function()
    CadenceDB = { intro = {}, boucle = { 3044, 1978 } }
    if not CadenceFrame:IsShown() then SlashCmdList.CADENCE("") end
    Cadence.Repartir()
    Cadence.Lance(3044)
    assertTrue(Cadence.aiguille ~= nil)
    Cadence.Lance(75)
    assertTrue(Cadence.dernierTir ~= nil)
    assertEquals(1, #Cadence.reels)
    assertEquals("boucle", Cadence.pos.liste); assertEquals(1, Cadence.pos.i) -- le tir ne bouge pas le suivi
    Cadence.Repartir()
    assertEquals(nil, Cadence.reels)
end)

test("Saut : un sort présent deux fois va à sa prochaine place après la position, pas à la première", function()
    CadenceDB = { intro = {}, boucle = { 3044, 1978, 2643, 1978, 5116 } }
    Cadence.Repartir()
    Cadence.Lance(3044); Cadence.Lance(1978); Cadence.Lance(2643) -- en 3
    Cadence.Lance(5116) -- saut en 5
    assertEquals(5, Cadence.pos.i)
    Cadence.Lance(1978) -- la suite du tour : le 2 (après 5, on repart du début)
    assertEquals(2, Cadence.pos.i)
    Cadence.Lance(1978) -- attendu 2643 en 3 ; 1978 hors ordre : sa prochaine place, le 4
    assertEquals(4, Cadence.pos.i)
end)

test("DebutTir : le départ du Tir automatique joue celui de l'intro et prévoit le premier tir après la visée", function()
    CadenceDB = { intro = { 19434, 75 }, boucle = { 3044 } }
    Cadence.Repartir()
    Cadence.vitesse = 2.5
    Cadence.Lance(19434)
    local t0 = GetTime()
    Cadence.DebutTir()
    assertEquals(2, Cadence.pos.i)
    local prevu = Cadence.dernierTir + (Cadence.vitesse or 0) -- vitesse relue par le rendu
    -- entre l'appel et maintenant : le rendu prend le temps qu'il veut (machine chargée)
    assertTrue(prevu >= t0 + 0.5 - 0.001 and prevu <= GetTime() + 0.5 + 0.001)
end)

test("Canalisation : sa durée, apprise par son nom, fait son arc ; l'aiguille part à son début", function()
    local id, vrai = 1978, C_Spell.GetSpellName -- instantané dans le simulateur, traité ici comme une canalisation
    C_Spell.GetSpellName = function(s) return s == id and "Fouet mental" or vrai(s) end
    CadenceDB = { intro = {}, boucle = { 3044, id }, canal = { ["Fouet mental"] = 3 } }
    local d, _, incant, canal = Cadence.Info(id)
    assertEquals(3, d); assertEquals(3, incant); assertTrue(canal)
    local _, total = Cadence.Calculer(CadenceDB.boucle)
    assertEquals(4.5, total)
    Cadence.Repartir()
    Cadence.Lance(id)
    local t = Cadence.aiguille.t
    Cadence.Repartir()
    C_Spell.GetSpellName = vrai
    assertEquals(1.5, t) -- son début, pas sa fin
end)

test("Boucle vide : le rond de base est là ; avec une baguette il dure un tir, et chaque tir relance l'aiguille", function()
    local classe, degats = UnitClass, UnitRangedDamage
    UnitClass = function() return "Prêtre", "PRIEST", 5 end
    UnitRangedDamage = function() return 1.8 end
    local ok, err = pcall(function()
        CadenceDB = { intro = { 589, 591 }, boucle = {} }
        if not CadenceFrame:IsShown() then SlashCmdList.CADENCE("") end
        Cadence.Repartir()
        assertEquals(1.8, CadenceFrame.total)
        assertEquals(1.8, (Cadence.Info(5019)))
        Cadence.Lance(589)
        assertEquals(nil, Cadence.aiguille)
        Cadence.Lance(5019)
        assertEquals(0, Cadence.aiguille.t); assertEquals(1.8, Cadence.aiguille.fin)
        UnitRangedDamage = function() return 0 end -- sans baguette : le rond gris seul
        Cadence.Repartir()
        assertEquals(0, CadenceFrame.total)
        local traits = 0
        for _, r in ipairs({ CadenceFrame.toile:GetRegions() }) do
            if r:IsShown() and r:GetObjectType() == "Line" then traits = traits + 1 end
        end
        assertTrue(traits >= 360, traits)
    end)
    UnitClass, UnitRangedDamage = classe, degats
    Cadence.Repartir()
    assert(ok, err)
end)

test("NoterCanal : note la durée sans erreur", function()
    local vrai = UnitChannelInfo
    UnitChannelInfo = function() return "Fouet mental", nil, nil, 1000, 4000 end
    CadenceDB = { intro = {}, boucle = {} }
    local ok, err = pcall(Cadence.NoterCanal)
    UnitChannelInfo = vrai
    assert(ok, err)
    assertEquals(3, CadenceDB.canal["Fouet mental"])
end)

test("Baguette dans l'intro : son tir sur la jambe, et autour d'une boucle plus courte que sa vitesse", function()
    local classe, degats = UnitClass, UnitRangedDamage
    UnitClass = function() return "Prêtre", "PRIEST", 5 end
    UnitRangedDamage = function() return 1.8 end
    CadenceDB = { intro = { 589, 5019, 8092 }, boucle = { 591 } }
    Cadence.Repartir()
    local v, n = Cadence.vitesse, #(Cadence.introTirs or {})
    UnitClass, UnitRangedDamage = classe, degats
    Cadence.Repartir()
    assertEquals(1.8, v); assertTrue(n >= 1, n)
    local t = Cadence.Tirs({}, { { id = 5019, debut = 0, incant = 1.2 } }, 1.5, 1.8, nil, function() return true end)
    assertEquals(1, #t) -- 1,7 tombe après le tour de 1,5 s : ramené dans le tour
end)

test("Instants : le premier sort de l'intro à 0, puis les durées cumulées, jusqu'à l'entrée dans la boucle", function()
    CadenceDB = { intro = { 3044, 1978 }, boucle = { 5116 } }
    Cadence.Repartir()
    local vus = {}
    for _, r in ipairs({ CadenceFrame.toile:GetRegions() }) do
        if r:IsShown() and r:GetObjectType() == "FontString" then vus[r:GetText() or ""] = true end
    end
    assertTrue(vus["0,0 s"] and vus["1,5 s"] and vus["3,0 s"])
end)

test("Info : une incantation négative rendue par le jeu vaut un sort instantané", function()
    local g = C_Spell.GetSpellInfo
    C_Spell.GetSpellInfo = function() return { castTime = -1000000 } end
    local ok, duree, _, incant = pcall(Cadence.Info, 13550)
    C_Spell.GetSpellInfo = g
    assertTrue(ok)
    assertEquals(1.5, duree)
    assertEquals(0, incant)
end)

test("Suite : les sorts en séquence, /petattack devant, le Tir automatique derrière, une macro à condition refusée", function()
    local vrai = GetMacroInfo
    local corps = { ["Attaque !"] = "#showtooltip Marque\n/petattack\n/cast Marque du chasseur", Soin = "/cast [@pet] Guérison" }
    GetMacroInfo = function(n) return n, 1, corps[n] end
    local s = Cadence.Suite({ "m:Attaque !", 3044, 75, "m:Soin" })
    GetMacroInfo = vrai
    local l = { strsplit("\n", s.texte) }
    assertEquals("/petattack", l[1])
    assertEquals("/castsequence reset=combat/target Marque du chasseur, " .. Cadence.Nom(3044), l[2])
    assertEquals("/cast !" .. Cadence.Nom(75), l[3])
    assertEquals(3, #l)
    assertEquals("Soin", s.refus[1])
    assertEquals("", Cadence.Suite({}).texte)
end)

test("Boutons : macro réécrite quand le rho change, touche donnée puis enlevée, pas de touche de déplacement", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044, 1978 } }
    if not (CadenceFrame and CadenceFrame:IsShown()) then SlashCmdList.CADENCE("") end
    Cadence.Repartir()
    assertTrue(CadenceBoucle:GetAttribute("macrotext1"):find(Cadence.Nom(1978), 1, true) ~= nil)
    assertTrue(CadenceIntro:IsShown())
    table.remove(CadenceDB.boucle, 2)
    Cadence.Repartir()
    assertTrue(CadenceBoucle:GetAttribute("macrotext1"):find(Cadence.Nom(1978), 1, true) == nil)
    local vrai = GetBindingAction
    GetBindingAction = function(k) return k == "Z" and "MOVEFORWARD" or "" end
    assertTrue(Cadence.ToucheAppuyee("boucle", "F"))
    assertEquals("F", CadenceDB.touches.boucle)
    assertTrue(not Cadence.ToucheAppuyee("boucle", "Z"))
    assertTrue(Cadence.ToucheAppuyee("intro", "F")) -- une touche, un bouton
    assertEquals(nil, CadenceDB.touches.boucle)
    assertTrue(Cadence.ToucheAppuyee("intro", "ESCAPE"))
    assertEquals(nil, CadenceDB.touches.intro)
    GetBindingAction = vrai
end)

test("Sorts cliquables : un clic lance le sort, la macro ou le tir ; clic droit retire ; rien n'y touche en combat", function()
    CadenceDB = { intro = { "m:Marque" }, boucle = { 3044, 75 } }
    if not (CadenceFrame and CadenceFrame:IsShown()) then SlashCmdList.CADENCE("") end
    Cadence.Repartir()
    local function boutons()
        local t = {}
        for _, c in ipairs({ CadenceFrame:GetChildren() }) do if c.liste and c:IsShown() then t[c.id] = c end end
        return t
    end
    local t = boutons()
    assertEquals("spell", t[3044]:GetAttribute("type1"))
    assertEquals(3044, t[3044]:GetAttribute("spell1"))
    assertEquals("Marque", t["m:Marque"]:GetAttribute("macro1"))
    assertEquals("/cast !" .. Cadence.Nom(75), t[75]:GetAttribute("macrotext1"))
    assertEquals(nil, t[3044]:GetAttribute("type2"))
    local vrai, post = InCombatLockdown, t[3044]:GetScript("PostClick")
    InCombatLockdown = function() return true end
    local ok, err = pcall(function()
        post(t[3044], "RightButton", false)
        Cadence.Rafraichir()
        assertEquals(2, #CadenceDB.boucle)
        assertTrue(t[3044]:IsShown())
    end)
    InCombatLockdown = vrai
    assert(ok, err)
    post(t[3044], "LeftButton", false)
    post(t[3044], "RightButton", true)
    assertEquals(2, #CadenceDB.boucle)
    post(t[3044], "RightButton", false)
    assertEquals(1, #CadenceDB.boucle)
    assertEquals(nil, boutons()[3044])
    assertEquals("macro", boutons()[75]:GetAttribute("type1")) -- le bouton resservi change d'action
    assertEquals(nil, boutons()[75]:GetAttribute("spell1"))
end)

test("Mesurer : dégâts par lancer, gardés par tenue ; un sort lancé sans dégâts vaut 0 ; « ? » sans mesure", function()
    CadenceDB = { intro = {}, boucle = {} }
    Cadence.enCombat = true
    Cadence.lancers = {}
    Cadence.Compter(1978); Cadence.Compter(1978); Cadence.Compter(1130)
    Cadence.enCombat = false
    Cadence.Mesurer({ [1978] = 300, [99] = 50 })
    assertEquals(150, Cadence.Degats(1978))
    assertEquals(0, Cadence.Degats(1130))
    assertEquals(nil, Cadence.Degats(3044))
    local tenue = Cadence.Tenue
    Cadence.Tenue = function() return "autre" end
    assertEquals(nil, Cadence.Degats(1978)) -- une autre tenue : à remesurer
    Cadence.Tenue = tenue
    assertEquals(150, Cadence.Degats(1978)) -- la remettre les retrouve
end)

test("Prevu : dégâts de l'intro et de la boucle divisés par leur durée ; « au moins » si une mesure manque", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044, 1978 } }
    local deg = { [1130] = 30, [3044] = 60, [1978] = 90 }
    local i, b, mi, mb = Cadence.Prevu(CadenceDB, function(id) return deg[id] end)
    local _, total = Cadence.Calculer(CadenceDB.boucle)
    -- sans tireur ni baguette dans le simulateur, pas de tirs à ajouter quand l'arme n'a pas de vitesse
    if Cadence.Arme() == 0 or select(2, UnitClass("player")) ~= "HUNTER" then
      assertEquals(30 / 1.5, i)
      assertEquals(150 / total, b)
    end
    assertTrue(not mi and not mb)
    deg[1978] = nil
    _, _, mi, mb = Cadence.Prevu(CadenceDB, function(id) return deg[id] end)
    assertTrue(not mi and mb)
end)

test("TexteDPS : arrondi, « au moins », « ? », écart signé seulement si sûr", function()
    assertEquals("≈ 85 DPS", Cadence.TexteDPS(84.6, false))
    assertEquals("au moins 40 DPS", Cadence.TexteDPS(40, true, 30, false))
    assertEquals("|cff999999? DPS|r", Cadence.TexteDPS(0, true))
    assertEquals("≈ 85 DPS  |cff40ff40+10|r", Cadence.TexteDPS(85, false, 75, false))
    assertEquals("≈ 70 DPS  |cffff4040-5|r", Cadence.TexteDPS(70, false, 75, false))
    assertEquals("", Cadence.TexteDPS(nil))
end)

test("DPS affiché sous la durée du tour, en construction", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044 }, degats = {} }
    CadenceDB.degats[Cadence.Tenue()] = { [3044] = { total = 120, n = 2 }, [1130] = { total = 30, n = 1 } }
    if not CadenceFrame:IsShown() then SlashCmdList.CADENCE("") end
    Cadence.Rafraichir()
    assertTrue(CadenceFrame.dpsBoucle:GetText():find("DPS") ~= nil)
    assertTrue(CadenceFrame.dpsIntro:GetText():find("DPS") ~= nil)
end)

test("Familier : ses dégâts mis à part, son DPS mesuré sur la durée des combats, ajouté aux deux parties s'il est là", function()
    CadenceDB = { intro = { 1130 }, boucle = { 3044 } }
    Cadence.enCombat = true
    Cadence.lancers = {}
    Cadence.Compter(3044)
    Cadence.enCombat = false
    Cadence.Mesurer({ [3044] = 60 }, 200, 10)
    Cadence.Mesurer({}, 100, 20)
    assertEquals(10, Cadence.Degats("familier")) -- 300 / 30 s
    assertEquals(60, Cadence.Degats(3044))
    local ue = UnitExists
    UnitExists = function(u) if u == "pet" then return true end return ue(u) end
    local deg = { [1130] = 30, [3044] = 60, familier = 10 }
    local i, b = Cadence.Prevu(CadenceDB, function(id) return deg[id] end)
    local i0, b0 = 30 / 1.5, 60 / select(2, Cadence.Calculer(CadenceDB.boucle))
    deg.familier = nil
    local _, _, mi, mb = Cadence.Prevu(CadenceDB, function(id) return deg[id] end)
    UnitExists = ue
    if Cadence.Arme() == 0 then assertEquals(i0 + 10, i); assertEquals(b0 + 10, b) end
    assertTrue(not mi and not mb) -- familier là, pas mesurable : le DPS du joueur seul, l'écart d'un changement reste affiché
end)

test("Sous la souris : chaque ligne des boutons vise d'abord l'ennemi survolé ; la case réécrit les boutons", function()
    local vrai = GetMacroInfo
    GetMacroInfo = function(n) return n, 1, "/petattack\n/cast Marque du chasseur" end
    local s = Cadence.Suite({ "m:Attaque !", 3044, 75 }, true)
    GetMacroInfo = vrai
    local l = { strsplit("\n", s.texte) }
    assertEquals("/petattack [@mouseover,harm,nodead][]", l[1])
    assertEquals("/castsequence [@mouseover,harm,nodead][] reset=combat/target Marque du chasseur, " .. Cadence.Nom(3044), l[2])
    assertEquals("/cast [@mouseover,harm,nodead][] !" .. Cadence.Nom(75), l[3])
    CadenceDB = { intro = {}, boucle = { 3044 } }
    if not CadenceFrame:IsShown() then SlashCmdList.CADENCE("") end
    Cadence.EcrireBoutons()
    assertTrue(CadenceFrame.survol:IsShown())
    assertTrue(not CadenceFrame.survol:GetChecked())
    CadenceFrame.survol:Click()
    assertTrue(CadenceDB.survol)
    assertTrue(CadenceBoucle:GetAttribute("macrotext1"):find("@mouseover", 1, true) ~= nil)
    CadenceFrame.survol:Click()
    assertEquals(nil, CadenceDB.survol)
    assertTrue(CadenceBoucle:GetAttribute("macrotext1"):find("@mouseover", 1, true) == nil)
end)

test("Familier absent du compteur : aucune mesure à 0 ; le journal de combat, interdit par le jeu, n'est pas écouté", function()
    local dm, pet, exists = C_DamageMeter, UnitGUID("player"), UnitGUID
    local total
    C_DamageMeter = {
        GetCombatSessionSourceFromType = function(_, _, guid)
            if guid == "Pet-1" then return total and { totalAmount = total } or nil end
            return { combatSpells = { { spellID = 3044, totalAmount = 60 } } }
        end,
        GetSessionDurationSeconds = function() return 10 end,
    }
    UnitGUID = function(u) if u == "pet" then return "Pet-1" end return u == "player" and pet or exists(u) end
    local ok, err = pcall(function()
        CadenceDB = { intro = {}, boucle = { 3044 } }
        Cadence.lancers = { [3044] = 1 }
        Cadence.Mesurer(Cadence.LireCompteur())
        assertNil(CadenceDB.familier)
        assertEquals(60, Cadence.Degats(3044))
        total = 50
        Cadence.Mesurer(Cadence.LireCompteur())
        assertEquals(5, Cadence.Degats("familier"))
    end)
    C_DamageMeter, UnitGUID = dm, exists
    assert(ok, err)
    assertNil(Cadence.familier)
end)
