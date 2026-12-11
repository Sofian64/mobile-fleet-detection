# mobile-fleet-detection

Application iOS de détection de flottes de mobiles : des téléphones qui se
déplacent ensemble (positions proches, vitesse et cap similaires).

Technologies : Swift, SwiftUI, CoreLocation, MapKit (iOS 17 et ultérieur).

## Version 1

Tout tourne dans l'application (pas de serveur).

- **GPS** : position, vitesse et cap du téléphone, affichés à l'écran
  (« — » si une valeur est inconnue). Le consentement est demandé avant la collecte.
- **Collecte** : boutons démarrer et arrêter. Chaque collecte crée un fichier
  `collecte_AAAA-MM-JJ_HH-MM-SS.csv`, visible dans l'appli Fichiers
  (Sur mon iPhone > FleetDetection).
- **Détection naïve** : regroupement des mobiles qui concordent sur une fenêtre
  de 10 s. Il faut au moins 2 mobiles pour former une flotte.
- **Carte** : une couleur par flotte, les mobiles isolés en gris.

### Format du fichier CSV

```
mobileId,timestamp,latitude,longitude,speed,course
3F2A…,2026-12-11T14:03:27.512Z,49.417900,2.826100,8.30,270.0
```

`timestamp` est en ISO 8601 (UTC), `speed` en m/s et `course` en degrés
(0 = nord). Une case vide indique une valeur inconnue.

### Détection

Deux mobiles **concordent** quand, avec la dernière position de chacun dans la
fenêtre :

| Critère | Seuil |
|---|---|
| Distance (haversine) | ≤ 30 m |
| Écart de vitesse | ≤ 1,5 m/s |
| Écart de cap, mesuré sur le cercle (359° et 1° : 2°) | ≤ 20° |

Les mobiles reliés directement ou par des intermédiaires forment une flotte.
Les mobiles qui roulent à moins de 2 m/s, ou dont le cap est inconnu, sont
ignorés. Le résultat est trié par identifiant et ne dépend que des horodatages
des positions : le même jeu de positions donne toujours le même résultat.

### Organisation du code

| Dossier | Rôle |
|---|---|
| `Model/` | `MobilePosition`, identifiant anonyme, mise en forme à l'écran |
| `Sources/` | Protocole `PositionSource` et source GPS réelle |
| `Collection/` | Format CSV et écriture du fichier |
| `Detection/` | `FleetDetector`, en Swift pur (testable sans iPhone) |
| `Views/` | Carte des flottes |

### Limites connues de la V1

- **Un seul téléphone** : l'appli ne voit que sa propre position. La carte
  montre donc un seul mobile, toujours isolé (gris). La détection de plusieurs
  mobiles est vérifiée par des tests automatiques avec des positions écrites à
  la main.
- **Effet de chaîne** : si A est proche de B, et B proche de C, alors A, B et C
  forment une flotte, même si A et C sont éloignés.
- **Véhicules qui se suivent** : deux voitures qui roulent ensemble ne se
  distinguent pas d'un bus (EXG-F-16 non traitée).
- **Bus à l'arrêt** : sous 2 m/s, les mobiles sont ignorés, donc un bus à
  l'arrêt n'est pas détecté.
- **Pas de suivi** : la détection repart de zéro à chaque position. Les
  numéros, et donc les couleurs, des flottes peuvent changer.
- **Collecte** : seulement quand l'appli est ouverte et l'écran allumé.
- **Période d'acquisition** : iOS n'envoie une position que lorsqu'il en a une
  nouvelle. Lors de l'essai du 11/12/2026 (84 positions en 2 min 49 s, à pied),
  74 intervalles sur 83 faisaient au plus 3 s, mais il y a eu des trous de 4 à
  33 s, à l'arrêt ou à l'intérieur. EXG-EF-01 n'est donc tenue qu'en partie.
- **Données brutes** : pas de filtrage des positions aberrantes et pas de calcul
  de la vitesse ou du cap s'ils manquent.

### Traçabilité des exigences

| Exigence | V1 | Où |
|---|---|---|
| EXG-F-01 Position | Oui | `GPSPositionSource`, `MobilePosition` |
| EXG-F-02 Vitesse et cap | Oui | `GPSPositionSource.makePosition` |
| EXG-F-03 Activer la collecte | Oui | `GPSViewModel.start`, `CSVRecorder` |
| EXG-F-04 Désactiver la collecte | Oui | `GPSViewModel.stop` |
| EXG-F-05 Transmettre les positions à l'agrégation | Oui, dans l'appli | `GPSViewModel.receive` |
| EXG-F-06, F-07 Réseau | Non concernées (pas de réseau en V1) | — |
| EXG-F-08 Fenêtre temporelle | Oui | `FleetDetector.detect` |
| EXG-F-09, F-10 Prétraitement | Non (V2) | — |
| EXG-F-11 Concordance | Oui | `FleetDetector.areTogether` |
| EXG-F-12 Au moins N mobiles | Oui (N = 2) | `DetectionSettings.minFleetSize` |
| EXG-F-13 à F-16 Suivi des flottes | Non (V2) | — |
| EXG-F-17 à F-23 Ligne et temps | Non (V3) | — |
| EXG-F-24 Carte des flottes | Oui | `FleetMapView` |
| EXG-F-25 Affichage des temps | Non (V3) | — |
| EXG-EF-01 Période ≤ 3 s | En partie : environ 1 mesure par seconde en mouvement, trous possibles à l'arrêt | `GPSPositionSource` |
| EXG-EF-06 Consentement | Oui | `ContentView` (alerte), autorisation iOS |
| EXG-EF-07 Identifiant anonyme | Oui | `MobileIdentity` |
| EXG-EF-09 iOS 17 | Oui | Cible du projet |
| EXG-EF-10 Reproductibilité | Oui | `FleetDetector` (tris, pas de `Date()`), tests |
| EXG-EF-02 à EF-05, EF-08 | Non mesurées en V1 | — |

### Essai sur iPhone (11/12/2026)

Sur iPhone 15 (iOS 18) : consentement, autorisation, affichage de la position,
de la vitesse et du cap (« — » à l'arrêt), carte, et fichier CSV récupéré et
vérifié (format, identifiant unique, vitesse cohérente avec la marche).

Installation : l'appli est signée avec l'équipe personnelle `F44P4MXLQJ`
(identifiant `fr.utc.sofianderbali.FleetDetection`). Avec un compte gratuit,
l'appli doit être réinstallée depuis Xcode tous les 7 jours.

### Tests

`FleetDetectionTests/` :
- conversion GPS et affichage ;
- format CSV ;
- détection : flotte, isolés, seuils, cap sur le cercle, effet de chaîne,
  fenêtre, ordre des positions.
