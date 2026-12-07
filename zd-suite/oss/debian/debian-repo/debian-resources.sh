#!/usr/bin/env bash

echo -e "\n========================================================"
echo -e "     LR's Nexus Linux Repositories"
echo -e "========================================================\n"

apt_pkg=()
apt_skipped=()
deb_pkg=()
src_code=()
app_img=()

apt_ready=0

# nexus-agent: -n/--dry-run validates catalogs and reports what would be
# installed, without installing, downloading, sourcing sources-list
# scripts, upgrading or touching the repository/Desktop
# (owner's request, 2026-12-05). Same behaviour as macos-resources.sh.
DRY_RUN=0

user=$(logname 2>/dev/null || echo "${SUDO_USER:-$USER}")
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"

# ---------------- PACKAGE MANAGERS ----------------

package_managers=(
    --apt
)

# ---------------- RESOURCE PARSER ----------------

nexus_parse_file() {
    local file="$1" directives="$2" handler="$3"
    local line number=0 status=0
    local section="" flag value manager
    local lines=() words=()

    if [[ ! -f "$file" || ! -r "$file" ]]; then
        printf 'Resource file missing or unreadable: %s\n' "$file" >&2
        return 1
    fi

    # Read before invoking installers, which may need the caller's stdin.
    while IFS= read -r line || [[ -n "$line" ]]; do
        lines+=("${line%$'\r'}")
    done < "$file" || return 1

    for line in "${lines[@]}"; do
        number=$((number + 1))

        [[ "$line" =~ ^[[:space:]]*# ]] && continue
        line="${line%%[[:space:]]#*}"

        IFS=$' \t' read -r -a words <<< "$line"
        (( ${#words[@]} )) || continue

        if [[ "${words[0]}" == -* ]]; then
            flag="${words[0]}"
            section=""

            # Validate directive.
            if [[ " $directives " != *" $flag "* ]]; then
                printf '%s:%s: Unknown directive: %s\n' \
                    "$file" "$number" "$flag" >&2
                status=1
                continue
            fi

            # Detect package manager section.
            for manager in "${package_managers[@]}"; do
                if [[ "$flag" == "$manager" ]]; then
                    section="$flag"
                    break
                fi
            done

            # Standalone section declaration.
            if [[ ${#words[@]} -eq 1 && -n "$section" ]]; then
                continue
            fi

            # Inline directive.
            if [[ ${#words[@]} -ne 2 ]]; then
                printf '%s:%s: %s requires one value\n' \
                    "$file" "$number" "$flag" >&2
                section=""
                status=1
                continue
            fi

            value="${words[1]}"

        else

            # Inherit the latest active section.
            if [[ -z "$section" || ${#words[@]} -ne 1 ]]; then
                printf '%s:%s: Invalid package entry\n' \
                    "$file" "$number" >&2
                status=1
                continue
            fi

            flag="$section"
            value="${words[0]}"
        fi

        if [[ "$value" == -* ]]; then
            printf '%s:%s: Invalid value: %s\n' \
                "$file" "$number" "$value" >&2
            status=1
            continue
        fi

        "$handler" "$flag" "$value" || status=1
    done

    return "$status"
}

# ---------------- REPOSITORY ----------------

repo="/home/${user}/Documents/nexus-linux"
store="$repo/debian-repo"

bkp=(
    "$repo/"
    "$repo/applications"
    "$store/src"
    "$store/deb"
    "$store/app-image"
)

# ---------------- INITIALIZATION ----------------

initialize_repository() {
    for path in "${bkp[@]}"; do
        mkdir -p "$path" || return 1
    done

    desk="/home/${user}/Desktop"

    mkdir -p "$desk/~Desktop" || return 1

    shopt -s nullglob

    for f in "$desk"/*; do
        [[ -f "$f" ]] || continue

        cp -r "$f" "$desk/~Desktop/"

        sudo chmod +x "$desk/~Desktop/$(basename "$f")"
    done

    shopt -u nullglob
}

# ---------------- FUNCTIONS ----------------

# Strip query string / fragment and return the last path component.
url_filename() {
    local clean="${1%%[\?#]*}"

    echo "${clean##*/}"
}

# Check whether an entry already exists in an array.
already_done() {
    local name="$1"
    local entry

    shift

    for entry in "$@"; do
        [[ "$entry" == "$name" ]] && return 0
    done

    return 1
}

# ---------------- DRY RUN ----------------

# Tag an entry for the summary: installed / would install.
dry_tag() {
    printf '%s (%s)' "$1" "$2"
}

# Check a download URL without downloading it. Returns non-zero
# if unreachable.
dry_url() {
    local url="$1" kind="$2"

    if command -v curl >/dev/null 2>&1; then
        if curl -fsIL --max-time 20 -o /dev/null "$url" 2>/dev/null ||
           curl -fsL --max-time 20 -r 0-0 -o /dev/null "$url" 2>/dev/null; then
            echo "[DRY][$kind] would download: $url"
            return 0
        fi
    elif wget -q --spider --timeout=20 "$url" 2>/dev/null; then
        echo "[DRY][$kind] would download: $url"
        return 0
    fi

    printf '[DRY][%s] URL unreachable: %s\n' "$kind" "$url" >&2
    return 1
}

# ---------------- APT PREPARATION ----------------

apt_prepare() {
    (( apt_ready )) && return 0

    export DEBIAN_FRONTEND=noninteractive
    export APT_LISTCHANGES_FRONTEND=none

    sudo dpkg --configure -a || return 1

    sudo apt-get update -y || return 1

    sudo -E apt-get -y \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        full-upgrade || return 1

    apt_ready=1
}

# ---------------- APT INSTALLED CHECK ----------------

apt_is_installed() {
    local pkg="$1"
    local status

    status="$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null)" ||
        return 1

    [[ "$status" == "install ok installed" ]]
}

# ---------------- APT INSTALLATION ----------------

install_apt() {
    local pkg="$1"

    # Validate Debian package name.
    if [[ ! "$pkg" =~ ^[a-z0-9][a-z0-9.+-]*(:[a-z0-9-]+)?$ ]]; then
        printf 'Invalid APT package: %s\n' "$pkg" >&2
        return 1
    fi

    # Skip packages already processed during this execution.
    if already_done "$pkg" "${apt_pkg[@]}" "${apt_skipped[@]}"; then
        echo "[APT] $pkg already processed, skipping"
        return 0
    fi

    if (( DRY_RUN )); then
        if apt_is_installed "$pkg"; then
            echo "[DRY][APT] $pkg already installed"
            apt_skipped+=("$pkg")
        elif apt-cache show "$pkg" >/dev/null 2>&1; then
            echo "[DRY][APT] $pkg: would install"
            apt_pkg+=("$(dry_tag "$pkg" "would install")")
        else
            # May come from a repo that --sources adds; not an error.
            echo "[DRY][APT] $pkg: would install (not in current apt lists; needs its repo from --sources)"
            apt_pkg+=("$(dry_tag "$pkg" "would install, repo not added yet")")
        fi
        return 0
    fi

    # Check the system package database.
    if apt_is_installed "$pkg"; then
        echo "[APT] $pkg already installed, skipping"

        apt_skipped+=("$pkg")

        return 0
    fi

    # Prepare APT once per execution.
    apt_prepare || return 1

    # Recheck after the system upgrade.
    if apt_is_installed "$pkg"; then
        echo "[APT] $pkg already installed, skipping"

        apt_skipped+=("$pkg")

        return 0
    fi

    echo -e "\n>>> [APT] Installing package: $pkg"

    if sudo -E apt-get -y \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        install "$pkg"; then

        apt_pkg+=("$pkg")

    else
        echo "!!! Failed to install: $pkg" >&2
        return 1
    fi
}

# ---------------- DEB INSTALLATION ----------------

run_deb() {
    local url="$1"
    local tmp="/tmp/$(url_filename "$url")"

    if (( DRY_RUN )); then
        dry_url "$url" DEB || return 1
        deb_pkg+=("$(dry_tag "$(url_filename "$url")" "would download")")
        return 0
    fi

    echo -e "\n[DEB] Downloading $url..."

    wget -q -L --show-progress "$url" -O "$tmp" || {
        echo "!!! Download failed: $url"
        return 1
    }

    # Install only when missing or when the download is newer
    # than what's installed.

    local pkg ver cur

    pkg="$(dpkg-deb -f "$tmp" Package 2>/dev/null)"
    ver="$(dpkg-deb -f "$tmp" Version 2>/dev/null)"

    [[ -n "$pkg" && -n "$ver" ]] || {
        echo "!!! Not a valid .deb: $url"
        return 1
    }

    cp "$tmp" "$store/deb/" || return 1

    if apt_is_installed "$pkg"; then

        cur="$(dpkg-query -W -f='${Version}' "$pkg")"

        if ! dpkg --compare-versions "$ver" gt "$cur"; then

            echo "[DEB] $pkg $cur Installed, download is $ver , current version is (UPDATED), skipping"

            deb_pkg+=("$(basename "$tmp")")

            return 0
        fi

        echo "[DEB] Updating $pkg $cur -> $ver"
    fi

    sudo apt-get install -y "$tmp" || return 1

    sudo apt-get install -f -y || return 1

    deb_pkg+=("$(basename "$tmp")")
}

# ---------------- APPIMAGE INSTALLATION ----------------

run_appimage() {
    local url="$1"
    local dest="/usr/local/bin/$(url_filename "$url")"

    if (( DRY_RUN )); then
        dry_url "$url" AppImage || return 1
        app_img+=("$(dry_tag "$dest" "would download")")
        return 0
    fi

    echo -e "\n[AppImage] Downloading $url..."

    sudo wget -q -L --show-progress "$url" -O "$dest" || {
        echo "!!! Download failed: $url"
        return 1
    }

    sudo chmod +x "$dest" || return 1

    cp "$dest" "$store/app-image/" || return 1

    sudo ln -sf "$dest" /usr/share/applications/ || return 1

    app_img+=("$dest")
}

# ---------------- TAR INSTALLATION ----------------

run_tar() {
    local url="$1"
    local dest="/usr/local/src"
    local filename

    filename="$(url_filename "$url")"

    local target_path="$dest/$filename"

    if (( DRY_RUN )); then
        dry_url "$url" TAR || return 1
        src_code+=("$(dry_tag "$target_path" "would download")")
        return 0
    fi

    echo -e "\n[TAR] Downloading $url..."

    sudo mkdir -p "$dest" || return 1

    sudo wget -q -L --show-progress "$url" -O "$target_path" || {
        echo "!!! Download failed: $url"
        return 1
    }

    echo -e "[TAR] Extracting $filename..."

    sudo tar -xf "$target_path" -C "$dest" || return 1

    cp "$target_path" "$store/src/" || return 1

    # Link any launcher shipped inside the archive.

    local member

    while IFS= read -r member; do
        [[ "$member" == *.desktop ]] || continue

        sudo ln -sf "$dest/$member" /usr/share/applications/

        echo "[TAR] Linked launcher: $(basename "$member")"

    done < <(
        sudo tar -tf "$target_path"
    )

    src_code+=("$target_path")
}

# ---------------- SUMMARY ----------------

print_summary() {
    echo -e "\n\n>>> APT Packages Installed :"
    echo -e "==========================================="

    printf '%s\n' "${apt_pkg[@]}"

    echo -e "\n\n>>> APT Packages Already Installed :"
    echo -e "==========================================="

    printf '%s\n' "${apt_skipped[@]}"

    echo -e "\n\n>>> DEB Packages :"
    echo -e "==========================================="

    printf '%s\n' "${deb_pkg[@]}"

    echo -e "\n\n>>> AppImages :"
    echo -e "==========================================="

    printf '%s\n' "${app_img[@]}"

    echo -e "\n\n>>> Source-Code :"
    echo -e "==========================================="

    printf '%s\n' "${src_code[@]}"
}

# ---------------- FILE DISPATCH ----------------

install_resource() {
    local flag="$1"
    local value="$2"

    case "$flag" in

        --sources)
            [[ "$value" == /* ]] || value="$SCRIPT_DIR/$value"

            if (( DRY_RUN )); then
                [[ -f "$value" && -r "$value" ]] || {
                    printf 'Unreadable source: %s\n' "$value" >&2
                    return 1
                }
                bash -n "$value" || return 1
                echo "[DRY][SOURCES] would run: $value (syntax OK)"
                return 0
            fi

            source "$value" || return 1
            ;;

        --packages)
            [[ "$value" == /* ]] || value="$SCRIPT_DIR/$value"

            echo -e "\n[PACKAGE MANAGERS] Entering: $value"

            local catalog_status=0

            # Recursive invocation.
            dispatch_file "$value" || catalog_status=$?

            echo "[PACKAGE MANAGERS] Leaving: $value"

            # Return to the original parser invocation.
            return "$catalog_status"
            ;;

        --apt)
            install_apt "$value"
            ;;

        --deb)
            run_deb "$value"
            ;;

        --appimage)
            run_appimage "$value"
            ;;

        --tar)
            run_tar "$value"
            ;;

        *)
            printf 'No handler implemented for: %s\n' "$flag" >&2
            return 1
            ;;
    esac
}

dispatch_file() {
    local depth=$(( ${depth:-0} + 1 ))

    # Prevent unlimited recursive catalog references.
    if (( depth > 2 )); then
        echo "Maximum catalog recursion depth exceeded" >&2
        return 1
    fi

    nexus_parse_file "$1" \
        "--sources --packages ${package_managers[*]} --deb --appimage --tar" \
        install_resource
}

# ---------------- USAGE ----------------

usage() {
    echo -e "\nUsage: $0 -f <envfile>"
    echo -e "       $0 --file <envfile>"
    echo -e "       $0 -n -f <envfile>   (dry run: check only, change nothing)"
}

if [[ $# -eq 0 ]]; then
    usage
    exit 1
fi

# ---------------- PARSE CLI ----------------

PARSED=$(getopt \
    --options f:nh \
    --longoptions file:,dry-run,help \
    --name "$0" -- "$@") || exit 1

eval set -- "$PARSED"

FILE=""
MODE_COUNT=0

while true; do
    case "$1" in

        -f|--file)
            FILE="$2"
            MODE_COUNT=$((MODE_COUNT + 1))
            shift 2
            ;;

        -n|--dry-run)
            DRY_RUN=1
            shift
            ;;

        -h|--help)
            usage
            exit 0
            ;;

        --)
            shift
            break
            ;;

        *)
            echo "Invalid option: $1"
            exit 1
            ;;
    esac
done

# ---------------- MODE VALIDATION ----------------

if [[ $MODE_COUNT -ne 1 || -z "$FILE" ]]; then
    echo "Specify exactly one --file"
    exit 1
fi

if (( $# )); then
    echo "Unexpected positional arguments" >&2
    exit 1
fi

if [[ ! -f "$FILE" || ! -r "$FILE" ]]; then
    printf 'Resource file missing or unreadable: %s\n' "$FILE" >&2
    exit 1
fi

# ---------------- INITIALIZATION ----------------

if (( DRY_RUN )); then
    echo -e "[DRY RUN] Checking only: nothing will be installed, downloaded or changed.\n"
else
    initialize_repository || exit 1
fi

echo -e "\n============================================"

# ---------------- EXECUTION ----------------

status=0

dispatch_file "$FILE" || status=$?

echo -e "\n============================================\n"

# ---------------- APPLICATIONS BACKUP ----------------

if (( DRY_RUN )); then
    echo -e "\n[DRY][APPLICATIONS] would rebuild $repo/applications from /usr/share/applications"
    print_summary
    exit "$status"
fi

echo -e "\n[APPLICATIONS] Rebuilding $repo/applications from /usr/share/applications..."

sudo rm -rf "$repo/applications"

mkdir -p "$repo/applications"

sudo cp -rP \
    /usr/share/applications/. \
    "$repo/applications/"

sudo chown -hR "$user:$user" "$repo/applications"

sudo chmod -R u+rwX "$repo/applications"

for f in "$repo/applications"/*.desktop; do
    [[ -f "$f" && ! -L "$f" ]] || continue

    chmod u+x "$f"

    gio set "$f" metadata::trusted true 2>/dev/null
done

# ---------------- FINAL SUMMARY ----------------

print_summary

exit "$status"