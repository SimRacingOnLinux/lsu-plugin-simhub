#!/usr/bin/env bash
#
# SimHub (https://www.simhubdash.com/) plugin for linux-simracing-utils. See
# plugins/example/ for how plugins work.

source "$(lsu helper dep lsu-bash --from "${BASH_SOURCE[0]}")/lsu-common.sh" || exit 1

lsu_plugin_init

SIMHUB_REPO="SHWotever/simhub"
SIMHUB_EXE="${WINEPREFIX}/drive_c/Program Files (x86)/SimHub/SimHubWPF.exe"
SIMHUB_LOG="${LSU_LOGDIR}/simhub_setup.log"

# SimHub maintains this itself and it is verbatim the upstream release tag, so
# it stays accurate even for installs this script did not perform. It is read
# straight from user.reg so a status check never has to start Wine. The
# uninstaller leaves the value behind, hence the check for the program.
simhub_installed_version() {
  [[ -f "${WINEPREFIX}/user.reg" ]] || return 0
  [[ -f "$SIMHUB_EXE" ]] || return 0

  sed -n '/^\[Software\\\\SimHub\]/,/^\[/ s/^"LastInstalledVersion"="\([^"]*\)"$/\1/p' \
    "${WINEPREFIX}/user.reg" \
    | head -n1
}

plugin_status() {
  lsu_result installed "$(simhub_installed_version)"
  lsu_result available "$(github_latest_tag "$SIMHUB_REPO")"
}

plugin_install() {
  local installed target workdir="${LSU_TMP}/simhub"

  installed="$(simhub_installed_version)"
  target="$(github_latest_tag "$SIMHUB_REPO")"

  lsu_should_install "SimHub" "$installed" "$target" \
    || lsu_skip "Skipping SimHub installation"

  lsu_require_dotnet_legacy_set

  if [[ -n "$installed" ]]; then
    lsu_info "Updating SimHub..."
  else
    lsu_info "Installing SimHub..."
  fi

  # The release JSON goes to a file first: piping curl into grep -m1 lets grep
  # close the pipe early, which fails curl with exit 23 under pipefail.
  local release_json="${workdir}/release.json" url
  mkdir -p "$workdir"
  curl -sL --fail -o "$release_json" "https://api.github.com/repos/${SIMHUB_REPO}/releases/latest" \
    || lsu_fail "Could not fetch the SimHub release info from GitHub"
  url="$(grep -m1 '"browser_download_url"' "$release_json" | cut -d '"' -f 4 || true)"
  [[ -n "$url" ]] || lsu_fail "No SimHub download found in the latest GitHub release"
  curl -sL --fail -o "${workdir}/simhub.zip" "$url" \
    || lsu_fail "Download failed for SimHub: ${url}"
  unzip -q -d "${workdir}/simhub" "${workdir}/simhub.zip"

  # The registry is not read back here: Wine writes it out lazily, and
  # /RESTARTAPPLICATIONS can leave SimHub running, so waiting on the
  # wineserver could block until the user closes it.
  wine "${workdir}"/simhub/SimHubSetup*.exe /TASKS="desktopicon,enablemotion,dashsandoverlays" /RESTARTAPPLICATIONS /VERYSILENT \
    >> "$SIMHUB_LOG" 2>&1 \
    || lsu_fail "Installation failed for SimHub, see ${SIMHUB_LOG}"

  [[ -f "$SIMHUB_EXE" ]] || lsu_fail "Installation failed for SimHub, see ${SIMHUB_LOG}"

  lsu_result version "${target:-$installed}"

  if [[ -n "$installed" ]]; then
    lsu_success "SimHub successfully updated."
  else
    lsu_success "SimHub successfully installed."
  fi
}

# SimHub's own Inno Setup uninstaller. It removes what the installer put
# there, so dashboards and settings SimHub wrote into its folder stay.
plugin_remove() {
  local dir="${SIMHUB_EXE%/*}" uninstaller

  if [[ -z "$(simhub_installed_version)" ]]; then
    lsu_info "SimHub is not installed."
  else
    uninstaller="$(ls "$dir"/unins*.exe 2> /dev/null | head -n1 || true)"
    [[ -n "$uninstaller" ]] \
      || lsu_unsupported "SimHub's uninstaller is missing, so SimHub stays. Delete ${dir} by hand to remove it."

    lsu_info "Uninstalling SimHub..."
    wine "$uninstaller" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART >> "$SIMHUB_LOG" 2>&1 || true

    # The uninstaller hands over to a copy of itself and can return early.
    for _ in {1..60}; do
      [[ -f "$SIMHUB_EXE" ]] || break
      sleep 1
    done
    [[ ! -f "$SIMHUB_EXE" ]] \
      || lsu_fail "SimHub could not be uninstalled. Close SimHub if it is running and try again, see ${SIMHUB_LOG}"
  fi

  lsu_remove_launchers 'Programs\SimHub\' 'Desktop\SimHub.lnk'

  if [[ -d "$dir" ]]; then
    lsu_info "Your SimHub settings and dashboards were left in ${dir}."
  fi
  lsu_success "SimHub removed."
}

lsu_plugin_dispatch "$@"
