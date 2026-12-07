#!/usr/bin/env bash
# Compatible with macOS /bin/bash 3.2.

echo -e "\n========================================================"
echo -e "     LR's Nexus macOS Resources"
echo -e "========================================================\n"

brew_pkg=()
cask_pkg=()
mas_pkg=()
dmg_pkg=()
pkg_pkg=()
src_code=()
appstore_url=()

brew_ready=0

# nexus-agent: -n/--dry-run validates catalogs and reports what would be
# installed, without installing, downloading, sourcing sources-list
# scripts or touching the repository/Desktop (owner's request, 2026-12-05).
DRY_RUN=0

user="$USER"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)" || exit 1

# ---------------- PACKAGE MANAGERS ----------------

package_managers=(
    --brew
    --cask
    --mas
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

    # Keep the caller's stdin available to installers.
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

repo="$HOME/Documents/nexus-macos"
store="$repo/macos-repo"
desk="$HOME/Desktop/~Desktop"
v12n="$HOME/Desktop/V12N"
pake="$HOME/Desktop/Apps"

bkp=(
    "$repo/"
    "$repo/applications"
    "$v12n"
    "$pake"
    "$desk"
    "$store/src"
    "$store/dmg"
    "$store/zip"
    "$store/pkg"
)

# ---------------- INITIALIZATION ----------------

initialize_repository() {
    local path link="$desk/Applications"

    for path in "${bkp[@]}"; do
        mkdir -p "$path" || return 1
    done

    # nexus-agent: Keep the Applications shortcut alongside the Finder aliases.
    if [[ -L "$link" && "$(readlink "$link")" == /Applications ]]; then
        return 0
    fi

    if [[ -e "$link" || -L "$link" ]]; then
        printf 'Refusing to replace existing Applications item: %s\n' "$link" >&2
        return 1
    fi

    ln -s /Applications "$desk/"
}

# ---------------- FUNCTIONS ----------------

already_done() {
    local name="$1" entry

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

# Check a download URL without downloading it (HEAD, then a 1-byte GET
# for servers that refuse HEAD). Returns non-zero if unreachable.
dry_url() {
    local url="$1" kind="$2"

    [[ "$url" == https://* ]] || {
        printf 'Expected HTTPS URL: %s\n' "$url" >&2
        return 1
    }

    if curl -fsIL --proto '=https' --proto-redir '=https' \
            --max-time 20 -o /dev/null "$url" 2>/dev/null ||
       curl -fsL --proto '=https' --proto-redir '=https' \
            --max-time 20 -r 0-0 -o /dev/null "$url" 2>/dev/null; then
        echo "[DRY][$kind] would download: $url"
        return 0
    fi

    printf '[DRY][%s] URL unreachable: %s\n' "$kind" "$url" >&2
    return 1
}

# Dry-run check for a Homebrew formula or cask.
dry_brew() {
    local kind="$1" pkg="$2" label

    [[ "$kind" == formula ]] && label=BREW || label=CASK

    if ! brew_environment 2>/dev/null; then
        echo "[DRY][$label] $pkg: would install (Homebrew not installed yet)"
        return 0
    fi

    if brew list --"$kind" "$pkg" >/dev/null 2>&1; then
        echo "[DRY][$label] $pkg already installed"
        return 0
    fi

    if ! brew info --"$kind" "$pkg" >/dev/null 2>&1; then
        printf '[DRY][%s] Unknown %s: %s\n' "$label" "$kind" "$pkg" >&2
        return 1
    fi

    echo "[DRY][$label] $pkg: would install"
    return 2
}

resource_path() {
    case "$1" in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$SCRIPT_DIR" "$1" ;;
    esac
}

# ---------------- HOMEBREW PREPARATION ----------------
brew_environment() {
    local brew_bin shell_env

    export HOMEBREW_NO_INSECURE_REDIRECT=1
    export HOMEBREW_CASK_OPTS=--require-sha
    export HOMEBREW_NO_ANALYTICS=1

    brew_bin="$(command -v brew)" ||
        brew_bin=/opt/homebrew/bin/brew

    [[ -x "$brew_bin" ]] || brew_bin=/usr/local/bin/brew

    [[ -x "$brew_bin" ]] || {
        printf 'Homebrew not found. Run --sources first.\n' >&2
        return 1
    }

    shell_env="$("$brew_bin" shellenv bash)" || return 1
    eval "$shell_env" || return 1
}

brew_prepare() {
    (( brew_ready )) && return 0

    brew update || return 1

    brew_ready=1
}

# ---------------- BREW INSTALLATION ----------------

install_brew() {
    local pkg="$1" rc=0

    if (( DRY_RUN )); then
        dry_brew formula "$pkg" || rc=$?
        (( rc == 1 )) && return 1
        (( rc == 2 )) && brew_pkg+=("$(dry_tag "$pkg" "would install")") ||
            brew_pkg+=("$(dry_tag "$pkg" installed)")
        return 0
    fi

    brew_environment || return 1


    if brew list --formula "$pkg" >/dev/null 2>&1; then
        echo "[BREW] $pkg already installed, skipping"
        brew_pkg+=("$pkg")
        return 0
    fi

    brew_prepare || return 1

    echo -e "\n>>> [BREW] Installing formula: $pkg"

    brew install --formula "$pkg" || return 1
    brew_pkg+=("$pkg")
}

# ---------------- CASK INSTALLATION ----------------

install_cask() {
    local pkg="$1" rc=0

    if (( DRY_RUN )); then
        dry_brew cask "$pkg" || rc=$?
        (( rc == 1 )) && return 1
        (( rc == 2 )) && cask_pkg+=("$(dry_tag "$pkg" "would install")") ||
            cask_pkg+=("$(dry_tag "$pkg" installed)")
        return 0
    fi

    brew_environment || return 1


    if brew list --cask "$pkg" >/dev/null 2>&1; then
        echo "[CASK] $pkg already installed, skipping"
        cask_pkg+=("$pkg")
        return 0
    fi

    brew_prepare || return 1

    echo -e "\n>>> [CASK] Installing app: $pkg"

    brew install --cask "$pkg" || return 1
    cask_pkg+=("$pkg")
}

# ---------------- MAS INSTALLATION ----------------

install_mas() {
    (( DRY_RUN )) || brew_environment || return 1

    local entry="$1"
    local id="${1#*=}"
    local installed

    # Accept numeric IDs and Name=ID entries.
    if [[ ! "$entry" =~ ^([^=]+=)?[0-9]+$ ]]; then
        printf 'Invalid App Store entry: %s\n' "$entry" >&2
        return 1
    fi

    if (( DRY_RUN )); then
        if command -v mas >/dev/null 2>&1 &&
           mas list 2>/dev/null | awk '{print $1}' | grep -qx "$id"; then
            echo "[DRY][MAS] $entry already installed"
            mas_pkg+=("$(dry_tag "$entry" installed)")
        else
            echo "[DRY][MAS] $entry: would install"
            mas_pkg+=("$(dry_tag "$entry" "would install")")
        fi
        return 0
    fi

    if ! command -v mas >/dev/null 2>&1; then
        install_brew mas || return 1
    fi

    installed="$(mas list)" || return 1

    if printf '%s\n' "$installed" |
        awk '{print $1}' |
        grep -qx "$id"; then

        echo "[MAS] $entry already installed, skipping"
        mas_pkg+=("$entry")

        return 0
    fi

    echo -e "\n>>> [MAS] Installing App Store app: $entry"

    mas install "$id" || return 1
    mas_pkg+=("$entry")
}

# ---------------- DOWNLOAD ----------------

# The caller dynamically scopes DOWNLOADED
# and the temporary directory.

download() {
    local url="$1" dir="$2" final name

    [[ "$url" == https://* ]] || {
        printf 'Expected HTTPS URL: %s\n' "$url" >&2
        return 1
    }

    echo -e "\n[DOWNLOAD] $url"

    final="$(
        cd "$dir" &&
        curl -fL \
            --proto '=https' \
            --proto-redir '=https' \
            --progress-bar \
            -O -J \
            -w '%{url_effective}' \
            "$url"
    )" || return 1

    DOWNLOADED="$(find "$dir" -type f -print -quit)"

    [[ -n "$DOWNLOADED" && -f "$DOWNLOADED" ]] || return 1

    # Stable download URLs do not always include
    # a useful filename.

    if [[ "$(basename "$DOWNLOADED")" != *.* ]]; then

        name="${final%%[\?#]*}"
        name="${name##*/}"

        if [[ "$name" == *.* && "$name" != . && "$name" != .. ]]; then

            mv "$DOWNLOADED" "$dir/$name" || return 1

            DOWNLOADED="$dir/$name"
        fi
    fi
}

# ---------------- APPLICATION VERIFICATION ----------------

verify_app() {
    local app="$1"

    codesign --verify --deep --strict "$app" || return 1

    spctl --assess --type execute "$app" || return 1

    echo "[VERIFY] $(basename "$app"): signature and Gatekeeper assessment OK"
}

app_version() {
    defaults read \
        "$1/Contents/Info" \
        CFBundleShortVersionString 2>/dev/null
}

# ---------------- FINDER ALIASES ----------------

refresh_app_alias() {
    local app_path="$1"
    local alias_dir alias_name status=0

    [[ -d "$app_path" ]] || return 1

    alias_name="$(basename "$app_path")"

    # Create genuine Finder aliases in both destinations.

    for alias_dir in "$repo/applications" "$desk"; do

        mkdir -p "$alias_dir" || {
            status=1
            continue
        }

        if osascript \
            -e 'on run argv' \
            -e 'set appFile to (POSIX file (item 1 of argv)) as alias' \
            -e 'set targetFolder to (POSIX file (item 2 of argv)) as alias' \
            -e 'set aliasName to item 3 of argv' \
            -e 'tell application "Finder"' \
            -e 'if exists item aliasName of targetFolder then' \
            -e 'set oldItem to item aliasName of targetFolder' \
            -e 'if class of oldItem is not alias file then error "Refusing to replace a non-alias item"' \
            -e 'delete oldItem' \
            -e 'end if' \
            -e 'make new alias file at targetFolder to appFile with properties {name:aliasName}' \
            -e 'end tell' \
            -e 'end run' \
            "$app_path" "$alias_dir" "$alias_name" >/dev/null; then

            echo "[ALIAS] Refreshed $alias_dir/$alias_name"

        else

            printf 'Could not refresh alias: %s/%s\n' \
                "$alias_dir" "$alias_name" >&2

            status=1
        fi
    done

    return "$status"
}

refresh_application_aliases() {
    local root app_path name status=0
    local seen=()

    # Includes pre-existing apps and apps installed
    # through Homebrew Cask or MAS.
    #
    # Prefer /Applications if the same bundle name
    # exists in both application directories.

    for root in /Applications "$HOME/Applications"; do

        [[ -d "$root" ]] || continue

        while IFS= read -r -d '' app_path; do

            name="$(basename "$app_path")"

            if already_done "$name" "${seen[@]}"; then

                printf '[ALIAS] Duplicate bundle name, skipping: %s\n' \
                    "$app_path"

                continue
            fi

            seen+=("$name")

            refresh_app_alias "$app_path" || status=1

        done < <(
            find "$root" \
                -maxdepth 2 \
                -type d \
                -name '*.app' \
                -prune \
                -print0
        )
    done

    return "$status"
}

# ---------------- PKG INSTALLATION ----------------

run_pkg_file() {
    local file="$1"

    pkgutil --check-signature "$file" || return 1

    spctl --assess --type install "$file" || return 1

    echo "[PKG] Installing $(basename "$file")"

    sudo installer -pkg "$file" -target /
}

# ---------------- APPLICATION INSTALLATION ----------------

install_from_dir() {
    local dir="$1"
    local item name ver cur target
    local status=0 found=0

    # Discover and install .app bundles.

    while IFS= read -r -d '' item; do

        found=1

        name="$(basename "$item")"
        target="/Applications/$name"

        verify_app "$item" || {
            status=1
            continue
        }

        ver="$(app_version "$item")"

        if [[ -d "$target" ]]; then

            cur="$(app_version "$target")"

            # Skip if installed version is equal or newer.

            if [[ -n "$ver" && -n "$cur" ]] &&
               [[ "$(printf '%s\n%s\n' "$cur" "$ver" |
                    sort -V | tail -1)" == "$cur" ]]; then

                echo "[APP] $name $cur already current, skipping"

                continue
            fi

            # Do not remove a working app if version
            # comparison is inconclusive.

            if [[ -z "$ver" || -z "$cur" ]]; then

                printf '[APP] Cannot compare versions: %s\n' \
                    "$name" >&2

                status=1

                continue
            fi

            echo "[APP] Updating $name $cur -> $ver"

            replace_app "$item" "$target" || {
                status=1
                continue
            }

        else

            echo "[APP] Copying $name to /Applications"

            ditto "$item" "$target" || {
                status=1
                continue
            }

        fi

    done < <(
        find "$dir" \
            -maxdepth 2 \
            -type d \
            -name '*.app' \
            -prune \
            -print0
    )

    # Discover and execute .pkg installers.

    while IFS= read -r -d '' item; do

        found=1

        run_pkg_file "$item" || status=1

    done < <(
        find "$dir" \
            -maxdepth 2 \
            \( -name '*.app' -type d -prune \) \
            -o \
            \( -name '*.pkg' -print0 \)
    )

    if (( ! found )); then

        printf 'No app or installer found in: %s\n' \
            "$dir" >&2

        return 1
    fi

    return "$status"
}

# ---------------- APPLICATION UPDATE ----------------

replace_app() {
    local item="$1" target="$2" staging

    staging="$(mktemp -d /Applications/.nexus-app.XXXXXXXX)" ||
        return 1

    # Stage the new application before replacing
    # the currently installed version.

    if ! ditto "$item" "$staging/new.app"; then

        rm -rf "$staging"

        return 1
    fi

    if ! mv "$target" "$staging/old.app"; then

        rm -rf "$staging"

        return 1
    fi

    if ! mv "$staging/new.app" "$target"; then

        # Restore the original application on failure.

        if mv "$staging/old.app" "$target"; then

            rm -rf "$staging"

        else

            printf 'Original app retained at: %s/old.app\n' \
                "$staging" >&2

        fi

        return 1
    fi

    rm -rf "$staging"
}

# ---------------- DMG INSTALLATION ----------------

install_dmg_file() {
    local file="$1" mnt status=0

    mnt="$(mktemp -d)" || return 1

    if ! hdiutil attach "$file" \
        -nobrowse \
        -readonly \
        -noautoopen \
        -mountpoint "$mnt" >/dev/null; then

        rmdir "$mnt"

        return 1
    fi

    install_from_dir "$mnt" || status=1

    hdiutil detach "$mnt" -quiet || return 1

    rmdir "$mnt" 2>/dev/null || true

    return "$status"
}

run_dmg() {
    local url="$1" dir DOWNLOADED status=0

    if (( DRY_RUN )); then
        dry_url "$url" DMG || return 1
        dmg_pkg+=("$(dry_tag "$(basename "${url%%[\?#]*}")" "would download")")
        return 0
    fi

    dir="$(mktemp -d)" || return 1

    if download "$url" "$dir" &&
       install_dmg_file "$DOWNLOADED" &&
       cp "$DOWNLOADED" "$store/dmg/"; then

        dmg_pkg+=("$(basename "$DOWNLOADED")")

    else

        status=1

    fi

    rm -rf "$dir"

    return "$status"
}

# ---------------- PKG RESOURCE ----------------

run_pkg() {
    local url="$1" dir DOWNLOADED status=0

    if (( DRY_RUN )); then
        dry_url "$url" PKG || return 1
        pkg_pkg+=("$(dry_tag "$(basename "${url%%[\?#]*}")" "would download")")
        return 0
    fi

    dir="$(mktemp -d)" || return 1

    if download "$url" "$dir" &&
       run_pkg_file "$DOWNLOADED" &&
       cp "$DOWNLOADED" "$store/pkg/"; then

        pkg_pkg+=("$(basename "$DOWNLOADED")")

    else

        status=1

    fi

    rm -rf "$dir"

    return "$status"
}

# ---------------- ZIP INSTALLATION ----------------

run_zip() {
    local url="$1" dir DOWNLOADED status=0

    if (( DRY_RUN )); then
        dry_url "$url" ZIP || return 1
        dmg_pkg+=("$(dry_tag "$(basename "${url%%[\?#]*}")" "would download")")
        return 0
    fi

    dir="$(mktemp -d)" || return 1

    if download "$url" "$dir" &&
       mkdir "$dir/extracted" &&
       ditto -x -k "$DOWNLOADED" "$dir/extracted" &&
       install_from_dir "$dir/extracted" &&
       cp "$DOWNLOADED" "$store/zip/"; then

        dmg_pkg+=("$(basename "$DOWNLOADED")")

    else

        status=1

    fi

    rm -rf "$dir"

    return "$status"
}

# ---------------- APP INSTALLATION ----------------

run_app() {
    local url="$1"
    local asset="${1%%[\?#]*}"

    case "$asset" in

        *.dmg)
            run_dmg "$url"
            ;;

        *.zip)
            run_zip "$url"
            ;;

        *)
            printf '%s\n' \
                '--app expects a DMG or ZIP URL; use --dmg or --zip for redirect URLs.' >&2

            return 1
            ;;

    esac
}

# ---------------- TAR INSTALLATION ----------------

run_tar() {
    local url="$1" dir DOWNLOADED filename
    local dest="/usr/local/src"
    local status=0

    if (( DRY_RUN )); then
        dry_url "$url" TAR || return 1
        src_code+=("$(dry_tag "$dest/$(basename "${url%%[\?#]*}")" "would download")")
        return 0
    fi

    dir="$(mktemp -d)" || return 1

    if download "$url" "$dir"; then

        filename="$(basename "$DOWNLOADED")"

        # Extract without root privileges,
        # then copy the extracted content.

        if mkdir "$dir/extracted" &&
           tar -xf "$DOWNLOADED" -C "$dir/extracted" &&
           sudo mkdir -p "$dest" &&
           sudo cp -R "$dir/extracted/." "$dest/" &&
           sudo cp "$DOWNLOADED" "$dest/$filename" &&
           cp "$DOWNLOADED" "$store/src/"; then

            src_code+=("$dest/$filename")

        else

            status=1

        fi

    else

        status=1

    fi

    rm -rf "$dir"

    return "$status"
}

# ---------------- SUMMARY ----------------

print_section() {
    printf '\n\n>>> %s :\n===========================================\n' "$1"

    shift

    if (( $# )); then
        printf '%s\n' "$@"
    fi
}

print_summary() {
    print_section "Brew Formulae" "${brew_pkg[@]}"
    print_section "Brew Casks" "${cask_pkg[@]}"
    print_section "Mac App Store (MAS)" "${mas_pkg[@]}"
    print_section "DMG / ZIP Resources" "${dmg_pkg[@]}"
    print_section "PKG Installers" "${pkg_pkg[@]}"
    print_section "Source-Code" "${src_code[@]}"
    print_section "App Store URLs" "${appstore_url[@]}"

    printf "\n\n===========================================\n"
}

# ---------------- FILE DISPATCH ----------------

install_resource() {
    local flag="$1"
    local value="$2"
    local catalog_status=0

    case "$flag" in

        --sources)

            value="$(resource_path "$value")"

            [[ -f "$value" && -r "$value" ]] || {
                printf 'Unreadable source: %s\n' "$value" >&2
                return 1
            }

            if (( DRY_RUN )); then
                bash -n "$value" || return 1
                echo "[DRY][SOURCES] would run: $value (syntax OK)"
                return 0
            fi

            source "$value" || return 1
            ;;

        --packages)

            value="$(resource_path "$value")"

            echo -e "\n[PACKAGE MANAGERS] Entering: $value"

            # Recursive invocation.

            dispatch_file "$value" || catalog_status=$?

            echo "[PACKAGE MANAGERS] Leaving: $value"

            # Return to the original parser invocation.

            return "$catalog_status"
            ;;

        --brew)
            install_brew "$value"
            ;;

        --cask)
            install_cask "$value"
            ;;

        --mas)
            install_mas "$value"
            ;;

        --dmg)
            run_dmg "$value"
            ;;

        --pkg)
            run_pkg "$value"
            ;;

        --zip)
            run_zip "$value"
            ;;

        --app)
            run_app "$value"
            ;;

        --tar)
            run_tar "$value"
            ;;

        --appstore)
            appstore_url+=("$value")
            ;;

        *)
            printf 'No handler implemented for: %s\n' \
                "$flag" >&2

            return 1
            ;;

    esac
}

dispatch_file() {
    local depth=$(( ${depth:-0} + 1 ))

    # Prevent unlimited recursive catalog references.

    if (( depth > 2 )); then

        printf 'Maximum catalog recursion depth exceeded\n' >&2

        return 1
    fi

    nexus_parse_file "$1" \
        "--sources --packages ${package_managers[*]} --dmg --pkg --zip --app --tar --appstore" \
        install_resource
}

# ---------------- USAGE ----------------

usage() {
    echo -e "\nUsage: $0 -f <envfile>"
    echo -e "       $0 --file <envfile>"
    echo -e "       $0 -n -f <envfile>   (dry run: check only, change nothing)"
}

# ---------------- PARSE CLI ----------------

# macOS ships BSD getopt.
# Parse the CLI options directly using Bash.

FILE=""
MODE_COUNT=0

while (( $# )); do

    case "$1" in

        -f|--file)

            [[ -n "${2:-}" && "$2" != -* ]] || {
                usage
                exit 1
            }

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

        *)

            printf 'Invalid option: %s\n' "$1" >&2

            usage

            exit 1
            ;;

    esac

done

# ---------------- MODE VALIDATION ----------------

if [[ $MODE_COUNT -ne 1 || -z "$FILE" ]]; then

    usage

    exit 1
fi

if [[ "$(uname -s)" != Darwin || $EUID -eq 0 ]]; then

    printf 'Run on macOS as your normal user, not with sudo.\n' >&2

    exit 1
fi

if [[ ! -f "$FILE" || ! -r "$FILE" ]]; then

    printf 'Resource file missing or unreadable: %s\n' \
        "$FILE" >&2

    exit 1
fi

# ---------------- INITIALIZATION ----------------

if (( DRY_RUN )); then
    echo -e "[DRY RUN] Checking only: nothing will be installed, downloaded or changed.\n"
else
    initialize_repository || exit 1
fi

# ---------------- EXECUTION ----------------

echo -e "\n============================================"

status=0

dispatch_file "$FILE" || status=$?

echo -e "\n============================================\n"

# ---------------- APPLICATION ALIASES ----------------

if (( DRY_RUN )); then
    echo -e "\n[DRY][APPLICATIONS] would refresh Finder aliases in:"
    printf '  %s\n' "$repo/applications" "$desk"
    printf '[DRY][APPLICATIONS] would link %s -> /Applications\n' "$desk/Applications"
else
    echo -e "\n[APPLICATIONS] Refreshing Finder aliases in:"

    printf '  %s\n' "$repo/applications" "$desk"

    refresh_application_aliases || status=1
fi

# ---------------- FINAL SUMMARY ----------------

print_summary

exit "$status"