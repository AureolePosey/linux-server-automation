# NordStack — Linux Server Automation

[![ShellCheck](https://github.com/AureolePosey/linux-server-automation/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/AureolePosey/linux-server-automation/actions/workflows/shellcheck.yml)

Projet DevOps d'automatisation du déploiement et de l'administration d'un serveur Linux avec Bash, Nginx, OpenSSH, UFW et Cron.

**Scénario :** NordStack souhaite déployer un serveur Web sécurisé, reproductible et supervisé, avec des sauvegardes automatiques et des outils de maintenance.

**Version cible :** 1.0.0

---

## Sommaire

- [Architecture](#architecture)
- [Fonctionnalités](#fonctionnalités)
- [Prérequis](#prérequis)
- [Installation](#installation)
- [Configuration](#configuration)
- [Scripts](#scripts)
- [Sécurité](#sécurité)
- [Maintenance et planification](#maintenance-et-planification)
- [Tests](#tests)
- [Captures d'écran](#captures-décran)
- [Difficultés rencontrées](#difficultés-rencontrées)
- [Limites et roadmap](#limites-et-roadmap)

## Architecture

```mermaid
flowchart TD
    A["Administrateur Linux"] --> B["setup.sh"]
    B --> C["Configuration settings.conf"]
    B --> D["Scripts d'installation"]
    D --> E["Installation des paquets"]
    D --> F["Gestion des utilisateurs"]
    D --> G["Durcissement SSH"]
    D --> H["Pare-feu UFW"]
    D --> I["Déploiement Nginx"]
    D --> J["Planification Cron"]
    I --> K["Site Web NordStack"]
    J --> L["Outils de maintenance"]
    L --> M["Sauvegardes"]
    L --> N["Contrôle des services"]
    L --> O["Informations système"]
    M --> P["Journaux et archives"]
    N --> P
    O --> P
```

## Fonctionnalités

- Installation automatisée des paquets nécessaires.
- Création d'un utilisateur de déploiement dédié.
- Configuration SSH sécurisée par clés.
- Pare-feu UFW avec règles minimales.
- Déploiement d'un site Web Nginx.
- Page d'erreur 404 personnalisée et endpoint `/health`.
- Sauvegardes compressées avec vérification et rétention.
- Surveillance périodique des services.
- Collecte d'informations système.
- Installation idempotente : les éléments déjà configurés ne sont pas inutilement modifiés.

## Prérequis

- Ubuntu 24.04 LTS recommandé.
- Accès à un compte administrateur disposant de privilèges sudo.
- Connexion Internet pour installer les paquets.
- Git, Bash et les outils standards Ubuntu.
- Une clé SSH publique pour l'utilisateur de déploiement.
- Un utilisateur administrateur existant avec une clé SSH fonctionnelle.

**Important avant l'installation :**

1. Adapter `SSH_ADMIN_USERS` dans `config/settings.conf` au nom réel de ton compte administrateur.
2. Vérifier que ce compte existe et dispose de droits sudo.
3. Vérifier que sa clé publique est déjà installée dans `~/.ssh/authorized_keys`.
4. Ajouter la clé publique destinée à `deploy` dans `config/deploy_authorized_keys.pub`.

Ne lance pas le durcissement SSH sans avoir vérifié ces prérequis : le script refuse volontairement de continuer si les utilisateurs autorisés n'existent pas.

## Installation

Cloner le dépôt :

```bash
git clone https://github.com/AureolePosey/linux-server-automation.git
cd linux-server-automation
```

Adapter la configuration :

```bash
nano config/settings.conf
```

Ajouter la clé publique de déploiement :

```bash
nano config/deploy_authorized_keys.pub
```

Rendre les scripts exécutables si nécessaire :

```bash
chmod +x setup.sh scripts/*.sh tools/*.sh
```

Lancer l'installation complète :

```bash
sudo ./setup.sh
```

Le programme exécute automatiquement les six étapes dans l'ordre et journalise leur progression.

Pour vérifier le site :

```bash
curl -I http://localhost
curl -i http://localhost/health
```

## Configuration

Tous les paramètres principaux sont centralisés dans `config/settings.conf`.

| Variable | Valeur par défaut | Description |
|---|---|---|
| `DEPLOY_USER` | `deploy` | Compte dédié au déploiement |
| `SSH_PORT` | `22` | Port SSH |
| `SSH_ADMIN_USERS` | `aureoledevops` | Administrateurs SSH existants |
| `SSH_ALLOWED_USERS` | Administrateurs + deploy | Comptes autorisés en SSH |
| `SITE_NAME` | `mon-site.local` | Nom du site |
| `SITE_PORT` | `80` | Port HTTP |
| `WEB_ROOT` | `/var/www/mon-site` | Répertoire du site |
| `BACKUP_SOURCE` | `$WEB_ROOT` | Source des sauvegardes |
| `BACKUP_DEST` | `/var/backups/mon-site` | Destination des archives |
| `BACKUP_RETENTION` | `5` | Nombre de sauvegardes conservées |
| `LOG_DIR` | `/var/log/devops-tool` | Répertoire des journaux |
| `PACKAGES` | nginx, openssh-server, git, curl, unzip, ufw | Paquets à installer |
| `SERVICES` | nginx, ssh | Services surveillés |
| `DISK_ALERT_THRESHOLD` | `80` | Seuil d'alerte disque en pourcentage |
| `BACKUP_CRON_SCHEDULE` | `0 2 * * *` | Sauvegarde quotidienne à 02 h |
| `SERVICES_CRON_SCHEDULE` | `*/5 * * * *` | Contrôle des services toutes les 5 minutes |
| `SYSINFO_CRON_SCHEDULE` | `0 * * * *` | Informations système toutes les heures |

Les paramètres SSH doivent être adaptés à l'environnement cible avant le premier lancement.


### Configuration par environnement

Le fichier `config/settings.conf` contient les paramètres communs du projet.

Pour personnaliser un serveur, le projet prend en charge `config/settings.local.conf`. Ce fichier est chargé automatiquement après `settings.conf`, s'il existe. Ses valeurs remplacent les valeurs communes.

Pour le créer, copier le modèle :

`cp config/settings.local.conf.example config/settings.local.conf`

Sur Azure, adapter notamment la variable `SSH_ADMIN_USERS` :

`SSH_ADMIN_USERS=("azureuser")`

Le modèle `settings.local.conf.example` est versionné dans Git, mais le fichier `settings.local.conf` est ignoré par `.gitignore`.

**Important :** ne jamais versionner les paramètres ou secrets propres à un serveur.

## Scripts

### Installation

| Fichier | Rôle |
|---|---|
| `setup.sh` | Orchestre les six étapes d'installation |
| `scripts/01_packages.sh` | Installe les paquets système |
| `scripts/02_users.sh` | Crée l'utilisateur deploy et configure ses permissions |
| `scripts/03_ssh_hardening.sh` | Sécurise la configuration SSH |
| `scripts/04_firewall.sh` | Configure le pare-feu UFW |
| `scripts/05_nginx.sh` | Déploie le site et configure Nginx |
| `scripts/06_cron.sh` | Active Cron et installe les tâches planifiées |

### Bibliothèque et configuration

| Fichier | Rôle |
|---|---|
| `lib/common.sh` | Fonctions communes de journalisation et de contrôle |
| `config/settings.conf` | Paramètres centralisés |
| `config/nginx-site.conf.template` | Modèle de configuration Nginx |
| `config/deploy_authorized_keys.pub` | Clé publique autorisée pour deploy |

### Outils de maintenance

| Fichier | Rôle |
|---|---|
| `tools/backup.sh` | Crée et vérifie les archives de sauvegarde |
| `tools/check_services.sh` | Vérifie les services et l'accessibilité du site |
| `tools/sysinfo.sh` | Collecte les informations système |

## Sécurité

Le projet applique plusieurs niveaux de protection :

**SSH**
- Authentification par clé publique.
- Authentification par mot de passe désactivée.
- Connexion directe de root désactivée.
- Liste explicite des utilisateurs autorisés.

**Principe du moindre privilège**
- Compte `deploy` séparé du compte administrateur.
- Permissions sudo limitées aux opérations Nginx nécessaires pour `deploy`.
- Sauvegardes exécutées avec les permissions root.

**Défense en profondeur**
- UFW bloque les connexions entrantes par défaut.
- Seuls les ports SSH et HTTP nécessaires sont autorisés.
- En-têtes HTTP de sécurité configurés dans Nginx.
- Configuration SSH vérifiée avant application.
- Scripts conçus pour être relancés sans dupliquer les configurations.

## Maintenance et planification

Les tâches sont installées dans `/etc/cron.d/devops-maintenance`.

| Tâche | Fréquence | Journal |
|---|---|---|
| Sauvegarde du site | Tous les jours à 02 h | `backup.log` |
| Contrôle des services | Toutes les 5 minutes | `check_services.log` |
| Informations système | Toutes les heures | `sysinfo.log` |

Les journaux communs sont stockés dans :

```text
/var/log/devops-tool/
```

Les archives de sauvegarde sont stockées dans :

```text
/var/backups/mon-site/
```

Le nombre de sauvegardes conservées est défini par `BACKUP_RETENTION`.

Commandes utiles :

```bash
# Vérifier les services
sudo ./tools/check_services.sh

# Lancer une sauvegarde
sudo ./tools/backup.sh

# Afficher les informations système
./tools/sysinfo.sh

# Consulter le journal commun
sudo tail -f /var/log/devops-tool/common.log

# Vérifier Cron
systemctl status cron
```

## Tests

Le projet contient des tests pour la bibliothèque commune dans `tests/test_common.sh`.

Contrôles qualité :

```bash
# Analyse statique
find . -type f -name "*.sh" -print0 | xargs -0 shellcheck

# Vérification de syntaxe
find . -type f -name "*.sh" -print0 | while IFS= read -r -d '' file; do
    bash -n "$file" || exit 1
done

# Vérification des modifications Git
git diff --check
```

Un test d'installation sur une nouvelle instance Ubuntu 24.04 est documenté dans [`docs/test-report.md`](docs/test-report.md).

Ce test couvre notamment l'installation complète, la seconde exécution, les contrôles HTTP, SSH, UFW, Cron et la sauvegarde.

## Captures d'écran

Les captures suivantes illustrent le fonctionnement et les contrôles de NordStack.

### 1. Site NordStack
![Site NordStack](docs/assets/site.png)

### 2. Installation complète
![Installation complète réussie](docs/assets/installation.png)

### 3. Idempotence de l'installation
![Test d'idempotence](docs/assets/idempotence.png)

### 4. Sécurité SSH et UFW
![Configuration de sécurité](docs/assets/security.png)

### 5. Auto-réparation des services
![Redémarrage automatique de Nginx](docs/assets/auto-recovery.png)

### 6. Intégration continue GitHub Actions
![Pipeline CI GitHub](docs/assets/github-ci.png)

### 7. Release v1.1.0
![Release GitHub v1.1.0](docs/assets/github-release.png)

## Difficultés rencontrées

Plusieurs problèmes ont été rencontrés et corrigés pendant le développement :

- **DNS sous WSL :** des pertes de résolution DNS ont perturbé les téléchargements et les opérations Git.
- **Variables d'environnement :** `envsubst` nécessite que les variables du modèle soient exportées correctement.
- **Accès SSH :** le durcissement doit vérifier l'existence des comptes administrateurs pour éviter de bloquer l'accès.
- **Socket SSH :** Ubuntu peut utiliser `ssh.socket` plutôt que le service SSH classique ; les vérifications doivent tenir compte de ce fonctionnement.
- **Fichiers `.gitkeep` :** leur présence dans les répertoires sources a nécessité une exclusion explicite lors du déploiement et des sauvegardes.

## Limites et roadmap

### Limites actuelles

- Les sauvegardes sont stockées sur le même disque que le serveur : elles ne protègent pas contre la perte complète du disque.
- Aucune alerte par e-mail ou notification externe n'est configurée.
- Le déploiement actuel cible principalement Ubuntu et les systèmes utilisant APT.
- La résolution DNS sous WSL peut nécessiter une configuration propre à l'environnement.
- **Déploiement Azure non réalisé :** la création de la VM a été bloquée par la stratégie Azure de restriction des régions autorisées sur l'abonnement Azure for Students. Le déploiement sur Azure reste donc non validé.

### Évolutions envisagées

- Mettre en place une stratégie de sauvegarde 3-2-1 avec stockage distant.
- Ajouter des alertes par e-mail.
- Conteneuriser les services avec Docker.
- Ajouter une pipeline CI/CD avec GitHub Actions.
- Automatiser le provisionnement avec Ansible.

---

## Auteur

**Auréole EDJEKPOTO**

Projet personnel de mise en pratique des compétences Linux, Bash, administration système et automatisation DevOps.

GitHub : [AureolePosey](https://github.com/AureolePosey)
