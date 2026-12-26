-- Les dégâts mesurés : ce qu'un lancer d'un sort inflige en moyenne, d'après les combats du personnage. En combat, on
-- compte les lancers ; à la sortie, le compteur de dégâts du jeu (C_DamageMeter, secret en combat) donne les dégâts de
-- chaque sort. Ils appartiennent à la tenue (l'équipement porté). Le Tir automatique et la baguette, eux, suivent la fiche
-- de personnage : on mesure un facteur (dégâts d'un tir ÷ dégâts moyens de l'arme), multiplié par la fiche.
-- Glossaire : research/rotation-graphe/CONTEXT.md, « Le DPS ».
local _, ns = ...
local TIR, BAGUETTE = 75, 5019

-- La tenue : les objets portés, par leur id. ponytail: sans les enchantements, à ajouter s'ils faussent les mesures.
function ns.Tenue()
  local t = {}
  for slot = 1, 18 do t[slot] = GetInventoryItemID("player", slot) or 0 end
  return table.concat(t, ",")
end

-- Les dégâts moyens de l'arme à distance, sur la fiche (nil s'ils sont secrets ou nuls).
function ns.Fiche()
  local _, mn, mx = UnitRangedDamage("player")
  if not mn or not mx or (issecretvalue and (issecretvalue(mn) or issecretvalue(mx))) then return nil end
  local m = (mn + mx) / 2
  return m > 0 and m or nil
end

local function mesures()
  CadenceDB.degats = CadenceDB.degats or {}
  CadenceDB.tirs = CadenceDB.tirs or {}
  local t = ns.Tenue()
  CadenceDB.degats[t] = CadenceDB.degats[t] or {}
  return CadenceDB.degats[t], CadenceDB.tirs
end

-- Ce qu'un lancer du sort inflige en moyenne, avec la tenue portée ; nil s'il n'a jamais été mesuré.
function ns.Degats(id)
  if not (id and CadenceDB) then return nil end
  local degats, tirs = mesures()
  if id == "familier" then -- son DPS, pas les dégâts d'un lancer
    local m = CadenceDB.familier
    return m and m.duree > 0 and m.total / m.duree or nil
  end
  if id == TIR or id == BAGUETTE then
    local m, fiche = tirs[id], ns.Fiche()
    return m and fiche and m.ref > 0 and fiche * m.total / m.ref or nil
  end
  local m = degats[id]
  return m and m.n > 0 and m.total / m.n or nil
end

-- Les lancers du combat en cours, par sort.
ns.lancers = {}
function ns.Compter(id)
  if ns.enCombat and id then ns.lancers[id] = (ns.lancers[id] or 0) + 1 end
end

-- À la sortie du combat : les dégâts de chaque sort lancé, lus au compteur du jeu, ajoutés aux mesures de la tenue. Un sort
-- lancé sans dégâts (une marque, un buff) est mesuré à 0. sorts : { [id] = dégâts } (le compteur, ou un test).
-- familier, duree : les dégâts du familier sur le combat et sa durée (il frappe sans que le rho y soit pour rien : on en
-- garde le DPS, ajouté tel quel au DPS prévu).
function ns.Mesurer(sorts, familier, duree)
  local lancers = ns.lancers
  ns.lancers = {}
  ns.avant = nil -- les mesures changent : l'écart d'avant n'a plus de sens
  if not (sorts and CadenceDB) then return end
  local degats, tirs = mesures()
  if duree and duree > 0 and familier then
    local m = CadenceDB.familier or { total = 0, duree = 0 }
    m.total, m.duree = m.total + familier, m.duree + duree
    CadenceDB.familier = m
  end
  local fiche = ns.Fiche()
  for id, n in pairs(lancers) do
    local d = sorts[id] or 0
    if id == TIR or id == BAGUETTE then
      if fiche then
        tirs[id] = tirs[id] or { total = 0, ref = 0 }
        tirs[id].total, tirs[id].ref = tirs[id].total + d, tirs[id].ref + n * fiche
      end
    else
      degats[id] = degats[id] or { total = 0, n = 0 }
      degats[id].total, degats[id].n = degats[id].total + d, degats[id].n + n
    end
  end
  ns.Rafraichir()
end

local function secret(x) return issecretvalue and issecretvalue(x) end

-- Les dégâts du familier au compteur, s'il y est une source à part (pas vérifié en jeu : scénario cadence-familier-2) ; nil
-- sinon. Le journal de combat est interdit aux add-ons sur Forever (refus à chaque chargement, vu le 20/12), et le compteur ne
-- marque pas les sorts du familier parmi ceux du joueur (isPet vide, vu le 12/12).
local function lireFamilier(dm)
  local guid = UnitGUID("pet")
  local ok, src = pcall(dm.GetCombatSessionSourceFromType, 1, 0, guid)
  local d = guid and ok and src and src.totalAmount
  if d and not secret(d) and d > 0 then return d end
end

-- Les dégâts du joueur par sort, au compteur du jeu, pour le combat qui vient de finir ; nil s'il n'en donne pas. Avec
-- ceux du familier (nil : pas mesurables) et la durée du combat.
function ns.LireCompteur()
  local dm = C_DamageMeter
  if not (dm and dm.GetCombatSessionSourceFromType) then return nil end
  local ok, src = pcall(dm.GetCombatSessionSourceFromType, 1, 0, UnitGUID("player")) -- Current, DamageDone
  if not ok or not src or not src.combatSpells then return nil end
  local sorts = {}
  for _, s in ipairs(src.combatSpells) do
    local id, d = s.spellID, s.totalAmount
    if not (secret(id) or secret(d)) then sorts[id] = (sorts[id] or 0) + d end
  end
  local duree = dm.GetSessionDurationSeconds and dm.GetSessionDurationSeconds(1)
  if secret(duree) then duree = nil end
  return sorts, lireFamilier(dm), duree
end
