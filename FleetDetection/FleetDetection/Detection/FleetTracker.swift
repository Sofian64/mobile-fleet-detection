import Foundation

/// Une flotte suivie dans le temps : son numéro ne change pas d'une détection à l'autre.
nonisolated struct TrackedFleet: Equatable {
    let id: Int                 // numéro stable : 1, 2, 3…
    let members: [String]       // identifiants des mobiles, triés
}

/// Suivi des flottes d'une fenêtre temporelle à la suivante (EXG-F-13).
/// Chaque groupe détecté reprend le numéro de l'ancienne flotte avec laquelle il
/// partage le plus de mobiles. Ses membres sont ceux du groupe, donc :
/// - un mobile qui ne concorde plus est retiré (descente du bus, EXG-F-14) ;
/// - un mobile qui concorde est ajouté (montée dans le bus, EXG-F-15).
/// Un groupe sans mobile en commun avec une ancienne flotte reçoit un nouveau numéro.
/// Swift pur et déterministe (EXG-EF-10).
nonisolated struct FleetTracker {

    /// Flottes suivies après la dernière mise à jour, triées par numéro.
    private(set) var fleets: [TrackedFleet] = []

    /// Prochain numéro libre (on ne réutilise jamais un ancien numéro).
    private var nextId = 1

    /// Met à jour le suivi avec une nouvelle détection et renvoie les flottes suivies.
    mutating func update(with result: DetectionResult) -> [TrackedFleet] {
        let groups = result.fleets                    // déjà triés par la détection

        // 1. Toutes les associations possibles (nouveau groupe, ancienne flotte)
        //    qui partagent au moins un mobile.
        var pairs: [(group: Int, id: Int, common: Int)] = []
        for (index, group) in groups.enumerated() {
            for fleet in fleets {
                let common = Set(fleet.members).intersection(group).count
                if common > 0 {
                    pairs.append((group: index, id: fleet.id, common: common))
                }
            }
        }

        // 2. On traite d'abord les associations qui partagent le plus de mobiles ;
        //    à égalité, le plus petit numéro puis le premier groupe (ordre fixe).
        pairs.sort { a, b in
            if a.common != b.common { return a.common > b.common }
            if a.id != b.id { return a.id < b.id }
            return a.group < b.group
        }

        // 3. Chaque groupe et chaque ancien numéro ne servent qu'une fois.
        var idOfGroup: [Int: Int] = [:]
        var usedIds: Set<Int> = []
        for pair in pairs where idOfGroup[pair.group] == nil && !usedIds.contains(pair.id) {
            idOfGroup[pair.group] = pair.id
            usedIds.insert(pair.id)
        }

        // 4. Les groupes restants sont de nouvelles flottes.
        var updated: [TrackedFleet] = []
        for (index, group) in groups.enumerated() {
            let id: Int
            if let known = idOfGroup[index] {
                id = known                            // même flotte qu'avant
            } else {
                id = nextId                           // nouvelle flotte
                nextId += 1
            }
            updated.append(TrackedFleet(id: id, members: group))
        }

        // Les anciennes flottes non retrouvées disparaissent.
        fleets = updated.sorted { $0.id < $1.id }
        return fleets
    }

    /// Numéro de la flotte d'un mobile, ou nil s'il est isolé.
    func fleetId(of mobileId: String) -> Int? {
        fleets.first { $0.members.contains(mobileId) }?.id
    }
}
