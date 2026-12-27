import Foundation

/// Phrases de Mole et leur traduction. Les clés sont en minuscules.
enum MoleTextTables {
    /// Tâches d'optimisation dans un aperçu : Mole les annonce au passé alors que rien n'est fait.
    static let planned: [String: String] = [
        "dns cache flushed": "Vider le cache DNS",
        "spotlight index verified": "Vérifier l'index Spotlight",
        "quicklook thumbnails refreshed": "Actualiser les miniatures Coup d'œil",
        "icon services cache rebuilt": "Reconstruire le cache des icônes",
        "app saved states optimized": "Nettoyer les états enregistrés des apps",
        "mdnsresponder restarted": "Redémarrer le service réseau mDNSResponder",
        "launchservices repaired": "Réparer LaunchServices",
        "file associations refreshed": "Actualiser les associations de fichiers",
    ]

    static let known: [String: String] = [
        // Nettoyage : catégories
        "user essentials": "Essentiels du compte",
        "app caches": "Caches des apps",
        "browsers": "Navigateurs",
        "cloud & office": "Cloud et bureautique",
        "developer tools": "Outils de développement",
        "apps & utilities": "Apps et utilitaires",
        "applications": "Applications",
        "virtualization": "Virtualisation",
        "application support": "Données des apps",
        "app leftovers": "Restes d'apps désinstallées",
        "apple silicon updates": "Mises à jour Apple Silicon",
        "device backups & firmware": "Sauvegardes d'appareils et firmwares",
        "time machine": "Time Machine",
        "large files": "Gros fichiers",
        "project artifacts": "Dossiers de compilation des projets",
        "system": "Système",

        // Nettoyage : éléments
        "user app cache": "Cache des apps du compte",
        "user app logs": "Journaux des apps du compte",
        "media analysis temp files": "Fichiers temporaires d'analyse des médias",
        "macos help system cache": "Cache de l'aide macOS",
        "maps geo tile cache": "Cache des cartes de Plans",
        "group containers logs/caches": "Journaux et caches des conteneurs partagés",
        "claude desktop bundled claude code old version": "Ancienne version de Claude Code incluse dans Claude",
        "time machine backups": "Sauvegardes Time Machine",
        "build artifacts": "Dossiers de compilation",
        "trash": "Corbeille",
        "would clean": "sera nettoyé",
        "would cleanup": "sera nettoyé",
        "scan incomplete, skipped remaining cleanup": "analyse incomplète, reste ignoré",
        "active version unknown": "version active inconnue",
        "mo purge": "voir la page Projets",

        // Optimisation : tâches
        "dns & spotlight check": "DNS et Spotlight",
        "finder cache refresh": "Cache du Finder",
        "app state cleanup": "États enregistrés des apps",
        "broken config repair": "Préférences endommagées",
        "network cache refresh": "Cache réseau",
        "database optimization": "Bases de données",
        "launchservices repair": "LaunchServices",
        "prevent finder .ds_store": "Fichiers .DS_Store du Finder",
        "legacy overrides": "Anciens réglages forcés",
        "network stack refresh": "Pile réseau",
        "permission repair": "Autorisations du dossier personnel",
        "spotlight optimization": "Index Spotlight",
        "spotlight orphan rules": "Règles Spotlight orphelines",
        "periodic maintenance": "Maintenance périodique",
        "shared file lists": "Listes de fichiers partagées",
        "disk health": "État du disque",
        "login items": "Ouverture de session",
        "quarantine database cleanup": "Base de quarantaine",
        "launch agents cleanup": "Agents de lancement",
        "notifications": "Notifications",
        "usage data": "Données d'utilisation",

        // Optimisation : résultats
        "dns cache flushed": "Cache DNS vidé",
        "spotlight index verified": "Index Spotlight vérifié",
        "quicklook thumbnails refreshed": "Miniatures Coup d'œil actualisées",
        "icon services cache rebuilt": "Cache des icônes reconstruit",
        "app saved states optimized": "États enregistrés des apps nettoyés",
        "mdnsresponder restarted": "Service réseau mDNSResponder redémarré",
        "launchservices repaired": "LaunchServices réparé",
        "file associations refreshed": "Associations de fichiers actualisées",
        "all preference files valid": "Tous les fichiers de préférences sont valides",
        "dns cache already refreshed": "Cache DNS déjà à jour",
        "mdnsresponder already restarted": "Service réseau mDNSResponder déjà redémarré",
        ".ds_store prevention already enabled on network & usb volumes": "Fichiers .DS_Store déjà bloqués sur les volumes réseau et USB",
        "no legacy app nap or disk-image overrides found": "Aucun ancien réglage forcé",
        "network stack already optimal": "Pile réseau déjà en ordre",
        "user directory permissions already optimal": "Autorisations déjà en ordre",
        "spotlight index already optimal": "Index Spotlight déjà en ordre",
        "spotlight search rules already clean": "Règles de recherche déjà en ordre",
        "not available on this macos version": "indisponible sur cette version de macOS",
        "failed to scan shared file lists": "Impossible de lire les listes de fichiers partagées",
        "set mole_enable_disk_verify=1 to enable": "désactivée par défaut dans Mole",
        "launch agents all healthy": "Agents de lancement en ordre",
        "quarantine database already clean": "Base de quarantaine déjà en ordre",
        "no sustained high-cpu bottleneck detected": "Aucune surcharge prolongée du processeur",

        // Résumés
        "dry run complete, no changes made": "Aperçu prêt, rien n'a encore été modifié",

        // État du système
        "excellent": "Excellent",
        "good": "Bon",
        "normal": "Normal",
        "fair": "Moyen",
        "poor": "Mauvais",
        "critical": "Critique",
        "warning": "Attention",
        "warn": "Attention",
        "service recommended": "Réparation recommandée",

        // Installeurs : emplacements
        "downloads": "Téléchargements",
        "desktop": "Bureau",
        "documents": "Documents",
        "library": "Bibliothèque",
        "shared": "Partagé",
        "unknown": "inconnu",
    ]

    /// Expressions régulières couvrant toute la phrase. Le premier motif qui correspond l'emporte.
    static let patterns: [(String, String)] = [
        ("skipped \\((.+)\\)", "ignoré ($1)"),
        ("Would apply 1 optimization", "1 optimisation à appliquer"),
        ("Would apply ([0-9]+) optimizations", "$1 optimisations à appliquer"),
        ("([0-9]+) unchanged", "$1 déjà en ordre"),
        ("1 skipped", "1 ignorée"),
        ("1 unavailable", "1 indisponible"),
        ("([0-9]+) skipped", "$1 ignorées"),
        ("([0-9]+) unavailable", "$1 indisponibles"),
        ("([0-9]+) failed", "$1 en échec"),
        ("Potential space: (.+)", "Espace récupérable : $1"),
        ("Space freed: (.+)", "Espace libéré : $1"),
        ("Free space: (.+)", "Espace libre : $1"),
        ("Free space now: (.+)", "Espace libre : $1"),
        ("Items: (.+)", "Éléments : $1"),
        ("Items cleaned: (.+)", "Éléments nettoyés : $1"),
        ("Categories: (.+)", "Catégories : $1"),
        ("Close these apps before database optimization: (.+)", "Ferme ces apps avant l'optimisation des bases de données : $1"),
        ("Periodic maintenance skipped \\((.+)\\)", "Maintenance périodique ignorée ($1)"),
        ("Disk verify skipped \\((.+)\\)", "Vérification du disque ignorée ($1)"),
        ("Login items all healthy \\(([0-9]+) checked\\)", "Éléments d'ouverture en ordre ($1 vérifiés)"),
        ("Notification Center database is healthy \\((.+)\\)", "Base du centre de notifications en ordre ($1)"),
        ("Knowledge database is healthy \\((.+)\\)", "Base des données d'utilisation en ordre ($1)"),
    ]

    /// Noms d'éléments à nettoyer.
    static let labelPatterns: [(String, String)] = [
        ("(.+) logs/caches", "Journaux et caches $1"),
        ("(.+) temp files", "Fichiers temporaires $1"),
        ("(.+) logs", "Journaux $1"),
        ("(.+) caches?", "Cache $1"),
    ]
}
