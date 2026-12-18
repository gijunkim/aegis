import Foundation

public extension Scenario {
    static var demoMagicThreat: Scenario {
        var scenario = demo
        scenario.title = "Illustrative magic-threat exercise"
        scenario.enemies = [
            Combatant(champion: "Example fire mage", role: "damage", damage: .magic, tags: ["spell", "burst"]),
            Combatant(champion: "Example ice mage", role: "control", damage: .magic, tags: ["spell", "cc"]),
            Combatant(champion: "Example storm mage", role: "damage", damage: .magic, tags: ["spell", "poke"])
        ]
        return scenario
    }

    static var demoPhysicalThreat: Scenario {
        var scenario = demo
        scenario.title = "Illustrative physical-threat exercise"
        scenario.enemies = [
            Combatant(champion: "Example archer", role: "ranged damage", damage: .physical, tags: ["attack", "crit"]),
            Combatant(champion: "Example duelist", role: "damage", damage: .physical, tags: ["attack", "on-hit"]),
            Combatant(champion: "Example skirmisher", role: "damage", damage: .physical, tags: ["attack", "physical-damage"])
        ]
        return scenario
    }

    /// Fictional mechanics and prices keep the demonstration separate from any
    /// claim about a current League patch or officially available item.
    static var demo: Scenario {
        Scenario(title: "Illustrative spellcaster exercise", patch: "Example rules v1 — not a League patch",
            sourceLabel: "Bundled fictional exercise; manually authored effects and costs", freshness: .illustrative,
            champion: "Example spellcaster", selfTags: ["spell", "magic-damage", "burst"], gold: 900,
            allies: [
                Combatant(champion: "Example archer", role: "ranged damage", damage: .physical, tags: ["attack", "crit"]),
                Combatant(champion: "Example guardian", role: "frontline", damage: .mixed, tags: ["frontline", "shield"])
            ],
            enemies: [
                Combatant(champion: "Example fire mage", role: "damage", damage: .magic, tags: ["spell", "burst"]),
                Combatant(champion: "Example ice mage", role: "control", damage: .magic, tags: ["spell", "cc"]),
                Combatant(champion: "Example duelist", role: "damage", damage: .physical, tags: ["attack"])
            ],
            heldAugments: [Augment(id: "demo-held-spell", name: "Practice spell focus",
                effect: "Fictional exercise effect: benefits spell use and haste.", tags: ["spell", "haste"])],
            offeredAugments: [
                Augment(id: "demo-offer-spell", name: "Practice spell echo",
                    effect: "Fictional exercise effect: adds a benefit after casting spells; exact interactions are unspecified.", tags: ["spell", "haste"]),
                Augment(id: "demo-offer-attack", name: "Practice attack rhythm",
                    effect: "Fictional exercise effect: benefits repeated attacks and on-hit effects.", tags: ["attack", "on-hit", "attack-speed"]),
                Augment(id: "demo-offer-guard", name: "Practice team guard",
                    effect: "Fictional exercise effect: provides a shield while taking a frontline role.", tags: ["shield", "frontline"])
            ],
            items: [
                Item(id: "demo-item-spell", name: "Example spell focus", cost: 2_400,
                    effect: "Fictional spell damage and haste item.", tags: ["spell", "magic-damage", "haste"],
                    components: [Component(id: "demo-component-wand", name: "Example wand", cost: 350)]),
                Item(id: "demo-item-mr", name: "Example magic ward", cost: 2_400,
                    effect: "Fictional magic-resist and health item.", tags: ["magic-resist", "health"],
                    components: [Component(id: "demo-component-cloak", name: "Example cloak", cost: 450)], exclusiveGroup: "demo-defense"),
                Item(id: "demo-item-armor", name: "Example armor guard", cost: 2_200,
                    effect: "Fictional armor and health item.", tags: ["armor", "health"],
                    components: [Component(id: "demo-component-plate", name: "Example plate", cost: 400)], exclusiveGroup: "demo-defense"),
                Item(id: "demo-item-antiheal", name: "Example healing check", cost: 2_300,
                    effect: "Fictional anti-heal effect applied by spells.", tags: ["anti-heal", "spell"],
                    components: [Component(id: "demo-component-wand", name: "Example wand", cost: 350)]),
                Item(id: "demo-item-attack", name: "Example attack focus", cost: 2_500,
                    effect: "Fictional attack-speed and on-hit item.", tags: ["attack", "on-hit", "attack-speed"],
                    components: [Component(id: "demo-component-bow", name: "Example bow", cost: 500)])
            ])
    }
}
