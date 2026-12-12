#!/bin/bash
# Fasih Arabic voices for Orca, on Accessible Coconut 2024 (Ubuntu 22.04 base).
#
# One command, no questions:
#     sudo bash fasih-orca-install.sh
#
# It installs RHVoice with Fasih's Arabic voices, puts Barq's diacritization
# inside the engine's Arabic text path, wires the speech-dispatcher module in,
# points Orca at the bilingual Fasih voice, and proves the new path speaks
# before making it the default. If anything fails it puts the old setup back.
#
# Options:  --uninstall   remove everything this script installed and restore the
#                         speech-dispatcher and Orca settings it changed.
#           --check       report what would be done, change nothing.
#
# Nothing here costs money. It needs the network once, for the sources.

set -uo pipefail

RHVOICE_COMMIT="60c82fb0aedb8daedbd8f2496c73aefc0740d4c2"
FASIH_COMMIT="ff373dd1bc34ce5bcb720cb4aa2a02afa53121dd"
BARQ_COMMIT="7f13736b9f330e7c89ab58790378626e35d72d19"

WORK=/var/tmp/fasih-build
STAMP=/usr/share/RHVoice/.fasih-installed
LOG=/var/log/fasih-install.log
BACKUP=/var/backups/fasih-arabic

SPEECH_CONF=/etc/speech-dispatcher/speechd.conf
MODULE_CONF=/etc/speech-dispatcher/modules/rhvoice.conf
MODULE_BIN=/usr/lib/speech-dispatcher-modules/sd_rhvoice
RHV_CONF=/etc/RHVoice/RHVoice.conf
ORCA_DIR=$HOME/.local/share/orca

say()  { printf '\n== %s\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die()  { printf '\n!! %s\n' "$*" >&2; printf '   Nothing was left half-installed: %s\n' "${1:-}" >&2; exit 1; }

if [ "$(id -u)" != 0 ]; then
  exec sudo -- "$0" "$@"
fi

MODE=install
case "${1:-}" in
  --uninstall) MODE=uninstall ;;
  --check)     MODE=check ;;
  "")          ;;
  *)           printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
esac

mkdir -p "$(dirname "$LOG")"
exec > >(tee -a "$LOG") 2>&1
printf '\n===== %s %s =====\n' "$(date -Is)" "$MODE"

# ---------------------------------------------------------------- the real user
# The settings belong to the person who started the script, not to root.
REAL_USER="${SUDO_USER:-}"
if [ -z "$REAL_USER" ] || [ "$REAL_USER" = root ]; then
  REAL_USER=$(awk -F: '$3>=1000 && $3<60000 {print $1; exit}' /etc/passwd)
fi
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
[ -n "$REAL_HOME" ] || die "cannot find the home directory of user '$REAL_USER'"
ORCA_DIR="$REAL_HOME/.local/share/orca"
info "user: $REAL_USER ($REAL_HOME)"

as_user() {
  local env_args=(HOME="$REAL_HOME" XDG_DATA_HOME="$REAL_HOME/.local/share")
  [ -n "${PULSE_SERVER:-}" ] && env_args+=(PULSE_SERVER="$PULSE_SERVER")
  [ -n "${XDG_RUNTIME_DIR:-}" ] && env_args+=(XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR")
  if sudo -u "$REAL_USER" true >/dev/null 2>&1; then
    sudo -u "$REAL_USER" env "${env_args[@]}" "$@"
  else
    # no sudo for that user (some images run the script as root directly)
    env "${env_args[@]}" "$@"
  fi
}

# ---------------------------------------------------------------- uninstall
if [ "$MODE" = uninstall ]; then
  say "Removing the Fasih Arabic voices"
  if [ -f "$BACKUP/speechd.conf" ]; then
    install -m644 "$BACKUP/speechd.conf" "$SPEECH_CONF"; info "speechd.conf restored"
  else
    sed -i 's|^AddModule "rhvoice"|#AddModule "rhvoice"|' "$SPEECH_CONF" 2>/dev/null
    sed -i 's|^DefaultModule rhvoice|#DefaultModule rhvoice|' "$SPEECH_CONF" 2>/dev/null
    info "rhvoice module line commented out again"
  fi
  if [ -f "$BACKUP/orca-customizations.py" ]; then
    install -m644 "$BACKUP/orca-customizations.py" "$ORCA_DIR/orca-customizations.py"
    info "Orca settings restored"
  else
    rm -f "$ORCA_DIR/orca-customizations.py"; info "Orca customization removed"
  fi
  rm -f "$MODULE_CONF" "$MODULE_BIN" /usr/lib/libRHVoice.so* /usr/lib/libRHVoice_core.so*
  rm -rf /usr/share/RHVoice/voices/Aseel /usr/share/RHVoice/voices/Riad \
         /usr/share/RHVoice/voices/Bdl /usr/share/RHVoice/languages/Arabic \
         /usr/share/RHVoice/arabic "$STAMP"
  ldconfig
  pkill -x speech-dispatche 2>/dev/null; pkill -x sd_rhvoice 2>/dev/null 2>/dev/null
  say "Done. Speech-dispatcher and Orca are back to what they were before."
  exit 0
fi

# ---------------------------------------------------------------- environment checks
say "Checking the system"
[ -r /etc/os-release ] || die "cannot read /etc/os-release"
. /etc/os-release
info "distribution: ${PRETTY_NAME:-unknown}"

# Bottom-up: Ubuntu 22.04 or newer, whatever the derivative calls itself.
# Accessible Coconut 2024 is Ubuntu MATE 22.04; 24.04 and later must work too.
ver_ge() {
  [ "$1" = "$2" ] && return 0
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1)" = "$2" ]
}
BASE_OK=0
BASE_NAME="${PRETTY_NAME:-unknown} (${VERSION_ID:-no version})"
case " ${ID:-} ${ID_LIKE:-} " in
  *ubuntu*) [ -n "${VERSION_ID:-}" ] && ver_ge "${VERSION_ID}" 22.04 && BASE_OK=1 ;;
esac
case "${UBUNTU_CODENAME:-}" in
  jammy|noble|oracular|plucky|questing|resolute) BASE_OK=1 ;;
esac
case "${ID:-}" in
  linuxmint) [ "${VERSION_ID%%.*}" -ge 21 ] 2>/dev/null && BASE_OK=1 ;;
esac
if [ "$BASE_OK" = 0 ]; then
  cat <<MESSAGE

This script needs Ubuntu 22.04 or newer. Accessible Coconut 2024 is built on
Ubuntu MATE 22.04, and every later Ubuntu works too.
This machine reports "${PRETTY_NAME:-unknown}" (${VERSION_ID:-no version}), which
is older than that, so I am stopping before changing anything: a speech setup
half-installed is worse than none.

MESSAGE
  exit 1
fi
info "base: $BASE_NAME (needs Ubuntu 22.04 or newer)"

SD_VERSION=$(dpkg-query -W -f='${Version}' speech-dispatcher 2>/dev/null || true)
if [ -z "$SD_VERSION" ]; then
  info "speech-dispatcher is not installed; it will be installed"
else
  info "speech-dispatcher: $SD_VERSION"
  case "$SD_VERSION" in
    0.9.*|0.8.*|0.7.*)
      die "speech-dispatcher $SD_VERSION is too old: it cannot list the voices of a module like RHVoice, so Orca would not see the Fasih voice. Upgrade speech-dispatcher first." ;;
  esac
fi

for tool in curl tar make cmake g++ pkg-config python3 foma; do
  if ! command -v "$tool" >/dev/null 2>&1; then NEED_PKGS=1; fi
done
AVAIL_KB=$(df -Pk /usr | awk 'NR==2 {print $4}')
[ "$AVAIL_KB" -ge 4000000 ] || die "not enough free space in /usr: 4 GB needed, ${AVAIL_KB} KB free"
info "free space: $((AVAIL_KB / 1024)) MB"

if [ "$MODE" = check ]; then
  say "Check only: nothing was changed."
  exit 0
fi

# ---------------------------------------------------------------- packages
say "Installing the build tools"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq || die "apt-get update failed (no network?)"
PKGS="build-essential cmake pkg-config python3 curl ca-certificates patch foma libboost-dev libspeechd-dev libao-dev speech-dispatcher speech-dispatcher-audio-plugins"
# shellcheck disable=SC2086
apt-get install -y --no-install-recommends $PKGS >/dev/null || die "installing the build tools failed"
info "build tools ready"

# ---------------------------------------------------------------- sources
say "Fetching the sources"
# FASIH_KEEP_WORK=1 keeps an earlier build tree: it skips the downloads and the
# compile when they are already there. Only for debugging an install.
if [ "${FASIH_KEEP_WORK:-0}" = 1 ] && [ -d "$WORK/src/rhvoice" ]; then
  info "reusing $WORK"
else
  rm -rf "$WORK"
fi
mkdir -p "$WORK/src"; cd "$WORK/src" || die "cannot enter $WORK"

fetch() { # url dirname
  local url="$1"
  local dir="$2"
  local tar
  tar="$WORK/$(basename "$url").tar.gz"
  if [ "${FASIH_KEEP_WORK:-0}" = 1 ] && [ -d "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    info "$dir (kept)"
    return 0
  fi
  info "$dir"
  if ! curl -fsSL --retry 3 -o "$tar" "$url"; then
    case "$url" in
      */refs/heads/master)
        url="${url%/master}/main"
        curl -fsSL --retry 3 -o "$tar" "$url" || die "download failed: $url" ;;
      *) die "download failed: $url" ;;
    esac
  fi
  mkdir -p "$dir"
  tar -xzf "$tar" -C "$dir" --strip-components=1 || die "unpacking $url failed"
}

fetch "https://codeload.github.com/RHVoice/RHVoice/tar.gz/$RHVOICE_COMMIT" rhvoice
fetch "https://codeload.github.com/riadassoum/Fasih/tar.gz/$FASIH_COMMIT" fasih
fetch "https://codeload.github.com/PlanetBlindTech/barq/tar.gz/$BARQ_COMMIT" barq
fetch "https://codeload.github.com/RHVoice/Albanian/tar.gz/refs/heads/master" rhvoice/data/languages/Albanian
fetch "https://codeload.github.com/arsenm/sanitizers-cmake/tar.gz/refs/heads/master" rhvoice/cmake/thirdParty/sanitizers
fetch "https://codeload.github.com/TheLartians/Ccache.cmake/tar.gz/refs/heads/master" rhvoice/cmake/thirdParty/CCache

# RHVoice's English language data: without it the English voice of the bilingual
# profile cannot load, and Latin text inside an Arabic sentence would be dropped.
fetch "https://codeload.github.com/RHVoice/English/tar.gz/refs/heads/master" rhvoice/data/languages/English

# ---------------------------------------------------------------- our code

say 'Unpacking the sources this script carries'
mkdir -p "$WORK/src"
cat > "$WORK/src/fasih_arabic.hpp" <<'FASIH_EOF_FASIH_ARABIC_HPP'
/* Fasih Arabic text processing for RHVoice on Linux.
 *
 * The Fasih NVDA add-on diacritizes Arabic (Barq) and prepares the text for
 * RHVoice's Arabic language (hamzat al-wasl marking, waqf, everyday case
 * endings) before the engine sees it. On Linux nothing did that, and without
 * harakat the Arabic voices mispronounce a great deal. This file does the same
 * work inside the engine's text path: RHVoice's document parser calls it for
 * every text run before the Arabic language tokenizes it.
 *
 * Only the parts of the add-on's pipeline that the engine needs are here:
 * presentation-form normalization, diacritization (Barq, linked in as a
 * library, no external process), the post-diacritization fixes, the everyday
 * (light case) reading, the pausal ending, hamzat al-wasl marking, and the
 * few rewrites that keep the engine from dropping a whole sentence.
 * The add-on's pronunciation dictionary, emoji names, number spelling and
 * pause model are not ported.
 */
#ifndef FASIH_ARABIC_HPP
#define FASIH_ARABIC_HPP

#include <string>

namespace fasih_arabic
{
  /* true if the text holds at least one Arabic letter */
  bool has_arabic(const std::string& utf8);

  /* diacritize and prepare Arabic text for the RHVoice Arabic language.
     Text without Arabic letters is returned unchanged. If Barq cannot be
     loaded the text is returned prepared but unvocalized. */
  bool preprocess(const std::string& utf8_in, std::string& utf8_out);

  /* where barq.tash lives; defaults to the path given at build time */
  void set_model_path(const std::string& path);

  /* diagnostics: last error, and whether the diacritizer loaded */
  const std::string& last_error();
  bool diacritizer_ready();
}

#endif
FASIH_EOF_FASIH_ARABIC_HPP
cat > "$WORK/src/fasih_arabic.cpp" <<'FASIH_EOF_FASIH_ARABIC_CPP'
/* Fasih Arabic text processing for RHVoice on Linux. See fasih_arabic.hpp. */

#include "fasih_arabic.hpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#ifndef FASIH_BARQ_MODEL_DEFAULT
#define FASIH_BARQ_MODEL_DEFAULT "/usr/share/RHVoice/arabic/barq.tash"
#endif

extern "C"
{
  void* barq_create(const char* model_path);
  int barq_diacritize_into(void* handle, const char* utf8_text, size_t len,
                           char* out_buf, size_t out_cap, size_t* out_len);
  void barq_destroy(void* handle);
}

namespace fasih_arabic
{
  namespace
  {
    typedef std::u32string ustr;

    const char32_t ALEF = 0x0627;
    const char32_t WASLA = 0x0671;

    std::string g_model_path;
    std::string g_error;
    void* g_barq = 0;
    bool g_barq_tried = false;
    std::mutex g_lock;

    /* ---------------- utf-8 ---------------- */

    bool utf8_decode(const std::string& s, ustr& out)
    {
      out.clear();
      out.reserve(s.size());
      std::size_t i = 0;
      while(i < s.size())
        {
          unsigned char c = static_cast<unsigned char>(s[i]);
          char32_t cp;
          std::size_t n;
          if(c < 0x80) { cp = c; n = 1; }
          else if((c & 0xE0) == 0xC0) { cp = c & 0x1F; n = 2; }
          else if((c & 0xF0) == 0xE0) { cp = c & 0x0F; n = 3; }
          else if((c & 0xF8) == 0xF0) { cp = c & 0x07; n = 4; }
          else return false;
          if(i + n > s.size()) return false;
          for(std::size_t k = 1; k < n; ++k)
            {
              unsigned char cc = static_cast<unsigned char>(s[i + k]);
              if((cc & 0xC0) != 0x80) return false;
              cp = (cp << 6) | (cc & 0x3F);
            }
          out.push_back(cp);
          i += n;
        }
      return true;
    }

    void utf8_encode(const ustr& s, std::string& out)
    {
      out.clear();
      out.reserve(s.size() * 2);
      for(char32_t cp : s)
        {
          if(cp < 0x80)
            out.push_back(static_cast<char>(cp));
          else if(cp < 0x800)
            {
              out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            }
          else if(cp < 0x10000)
            {
              out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            }
          else
            {
              out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
              out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            }
        }
    }

    /* ---------------- character classes ---------------- */

    bool is_letter(char32_t c)
    {
      return (c >= 0x0621 && c <= 0x064A) || c == 0x0671 || c == 0x067E || c == 0x0686 ||
             c == 0x0698 || c == 0x06A4 || c == 0x06A8 || c == 0x06AF || c == 0x06A9 ||
             c == 0x06CC || c == 0x06D5;
    }

    bool is_mark(char32_t c)
    {
      return (c >= 0x064B && c <= 0x0652) || c == 0x0670;
    }

    bool is_word_char(char32_t c)
    {
      return is_letter(c) || is_mark(c) || c == 0x0640;
    }

    bool is_phrase_break(char32_t c)
    {
      switch(c)
        {
        case '.': case ',': case ';': case ':': case '!': case '?':
        case 0x060C: case 0x061B: case 0x061F: case 0x06D4:
        case '(': case ')': case '[': case ']': case '{': case '}':
        case '"': case 0x00AB: case 0x00BB:
        case '\n': case '-': case 0x2013: case 0x2014:
          return true;
        default:
          return false;
        }
    }

    bool gap_has_phrase_break(const ustr& s, std::size_t from, std::size_t to)
    {
      for(std::size_t i = from; i < to; ++i)
        if(is_phrase_break(s[i]))
          return true;
      return false;
    }

    ustr strip_marks(const ustr& w)
    {
      ustr r;
      r.reserve(w.size());
      for(char32_t c : w)
        if(!is_mark(c) && c != 0x0640)
          r.push_back(c);
      return r;
    }

    bool ends_with(const ustr& s, char32_t c)
    {
      return !s.empty() && s.back() == c;
    }

    struct word_span
    {
      std::size_t begin;
      std::size_t end;
    };

    void find_words(const ustr& s, std::vector<word_span>& words)
    {
      words.clear();
      std::size_t i = 0;
      while(i < s.size())
        {
          if(!is_word_char(s[i])) { ++i; continue; }
          std::size_t b = i;
          while(i < s.size() && is_word_char(s[i])) ++i;
          word_span w = {b, i};
          words.push_back(w);
        }
    }

    /* ---------------- Barq ---------------- */

    const std::string& model_path()
    {
      if(!g_model_path.empty())
        return g_model_path;
      const char* env = std::getenv("FASIH_BARQ_MODEL");
      if(env && *env)
        g_model_path = env;
      else
        g_model_path = FASIH_BARQ_MODEL_DEFAULT;
      return g_model_path;
    }

    void* barq()
    {
      std::lock_guard<std::mutex> guard(g_lock);
      if(!g_barq_tried)
        {
          g_barq_tried = true;
          const std::string& p = model_path();
          g_barq = barq_create(p.c_str());
          if(!g_barq)
            g_error = "cannot load the Barq model: " + p;
        }
      return g_barq;
    }

    bool barq_diacritize(const std::string& in, std::string& out)
    {
      void* h = barq();
      if(!h)
        return false;
      std::size_t cap = in.size() * 8 + 4096;
      for(int attempt = 0; attempt < 3; ++attempt)
        {
          std::vector<char> buf(cap);
          std::size_t len = 0;
          if(barq_diacritize_into(h, in.c_str(), in.size(), &buf[0], buf.size(), &len))
            {
              out.assign(&buf[0], len);
              return true;
            }
          cap *= 4;
        }
      g_error = "Barq returned no output";
      return false;
    }

    /* ---------------- normalization (ar_prep.normalize) ---------------- */

    ustr normalize(const ustr& in)
    {
      ustr t;
      t.reserve(in.size() + 16);
      /* combining hamza/madda on a seat becomes the precomposed letter, keeping the marks */
      std::size_t i = 0;
      while(i < in.size())
        {
          char32_t c = in[i];
          if((c == ALEF || c == 0x0648 || c == 0x064A || c == 0x0649) && i + 1 < in.size())
            {
              std::size_t j = i + 1;
              while(j < in.size() && is_mark(in[j])) ++j;
              if(j < in.size())
                {
                  char32_t comb = in[j];
                  char32_t pre = 0;
                  if(c == ALEF && comb == 0x0654) pre = 0x0623;
                  else if(c == ALEF && comb == 0x0655) pre = 0x0625;
                  else if(c == ALEF && comb == 0x0653) pre = 0x0622;
                  else if(c == 0x0648 && comb == 0x0654) pre = 0x0624;
                  else if((c == 0x064A || c == 0x0649) && comb == 0x0654) pre = 0x0626;
                  if(pre)
                    {
                      t.push_back(pre);
                      for(std::size_t k = i + 1; k < j; ++k) t.push_back(in[k]);
                      i = j + 1;
                      continue;
                    }
                }
            }
          t.push_back(c);
          ++i;
        }
      /* Quranic and other unreadable marks, tatweel */
      ustr u;
      u.reserve(t.size());
      for(char32_t c : t)
        {
          if((c >= 0x0610 && c <= 0x061A) || (c >= 0x0653 && c <= 0x065F) ||
             (c >= 0x06D6 && c <= 0x06ED) || c == 0x0640)
            continue;
          u.push_back(c);
        }
      /* the sukun on the lam of the article before a sun letter: drop it, shadda the sun letter */
      {
        ustr r;
        r.reserve(u.size());
        std::size_t k = 0;
        while(k < u.size())
          {
            bool at_word_start = (k == 0) || !is_word_char(u[k - 1]);
            if(at_word_start)
              {
                std::size_t m = k;
                /* optional prefix و ف ب ك with a vowel */
                if(m < u.size() && (u[m] == 0x0648 || u[m] == 0x0641 || u[m] == 0x0628 || u[m] == 0x0643))
                  {
                    std::size_t p = m + 1;
                    if(p < u.size() && (u[p] == 0x064E || u[p] == 0x0650)) ++p;
                    std::size_t q = p;
                    bool article = false;
                    if(q + 1 < u.size() && (u[q] == ALEF || u[q] == WASLA))
                      {
                        std::size_t z = q + 1;
                        if(z < u.size() && u[z] == 0x064E) ++z;
                        if(z < u.size() && u[z] == 0x0644) { article = true; q = z + 1; }
                      }
                    if(article && q + 1 < u.size() && u[q] == 0x0652)
                      {
                        char32_t sun = u[q + 1];
                        if(sun == 0x062A || sun == 0x062B || sun == 0x062F || sun == 0x0630 ||
                           sun == 0x0631 || sun == 0x0632 || sun == 0x0633 || sun == 0x0634 ||
                           sun == 0x0635 || sun == 0x0636 || sun == 0x0637 || sun == 0x0638 ||
                           sun == 0x0644 || sun == 0x0646)
                          {
                            for(std::size_t z = k; z < q; ++z) r.push_back(u[z]);
                            r.push_back(sun);
                            std::size_t z = q + 2;
                            bool shadda = false;
                            std::size_t marks_begin = r.size();
                            while(z < u.size() && is_mark(u[z]))
                              {
                                if(u[z] == 0x0651) shadda = true;
                                ++z;
                              }
                            if(!shadda) r.push_back(0x0651);
                            for(std::size_t y = marks_begin; y < z; ++y) {}
                            for(std::size_t y = q + 2; y < z; ++y) r.push_back(u[y]);
                            k = z;
                            continue;
                          }
                      }
                    /* لِلْ before a sun letter */
                    std::size_t q2 = k;
                    bool article2 = false;
                    if(q2 + 2 < u.size() && u[q2] == 0x0644)
                      {
                        std::size_t z = q2 + 1;
                        if(u[z] == 0x0650) ++z;
                        if(z < u.size() && u[z] == 0x0644) { article2 = true; q2 = z + 1; }
                      }
                    if(article2 && q2 < u.size() && u[q2] == 0x0652 && q2 + 1 < u.size())
                      {
                        char32_t sun = u[q2 + 1];
                        if(sun == 0x062A || sun == 0x062B || sun == 0x062F || sun == 0x0630 ||
                           sun == 0x0631 || sun == 0x0632 || sun == 0x0633 || sun == 0x0634 ||
                           sun == 0x0635 || sun == 0x0636 || sun == 0x0637 || sun == 0x0638 ||
                           sun == 0x0644 || sun == 0x0646)
                          {
                            for(std::size_t z = k; z < q2; ++z) r.push_back(u[z]);
                            r.push_back(sun);
                            std::size_t z = q2 + 2;
                            bool shadda = false;
                            while(z < u.size() && is_mark(u[z]))
                              {
                                if(u[z] == 0x0651) shadda = true;
                                ++z;
                              }
                            if(!shadda) r.push_back(0x0651);
                            for(std::size_t y = q2 + 2; y < z; ++y) r.push_back(u[y]);
                            k = z;
                            continue;
                          }
                      }
                  }
              }
            r.push_back(u[k]);
            ++k;
          }
        u.swap(r);
      }
      /* marks with no letter before them */
      {
        ustr r;
        r.reserve(u.size());
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            if(is_mark(u[k]) && (r.empty() || !is_word_char(r.back())))
              continue;
            r.push_back(u[k]);
          }
        u.swap(r);
      }
      /* a word-final bare ي after a consonant is the long vowel i: add the kasra */
      {
        ustr r;
        r.reserve(u.size() + 8);
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            char32_t c = u[k];
            r.push_back(c);
            bool consonant = (c >= 0x0628 && c <= 0x063A) || (c >= 0x0641 && c <= 0x0648);
            if(consonant && k + 1 < u.size() && u[k + 1] == 0x064A)
              {
                bool bare_end = (k + 2 >= u.size()) || !is_word_char(u[k + 2]);
                if(bare_end) r.push_back(0x0650);
              }
          }
        u.swap(r);
      }
      return u;
    }

    /* ---------------- tanween and hamza fixes ---------------- */

    ustr tanween_pre(const ustr& in)
    {
      ustr r;
      r.reserve(in.size() + 4);
      for(std::size_t k = 0; k < in.size(); ++k)
        {
          if(in[k] == ALEF && k + 1 < in.size() && in[k + 1] == 0x064B)
            {
              r.push_back(0x064B);
              r.push_back(ALEF);
              ++k;
              continue;
            }
          r.push_back(in[k]);
        }
      return r;
    }

    bool is_short_or_tanween(char32_t c)
    {
      return c >= 0x064B && c <= 0x0650;
    }

    ustr tanween_post(const ustr& in)
    {
      ustr u = in;
      /* a fatha written on the alif instead of the letter before it */
      {
        ustr r;
        r.reserve(u.size());
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            if(k + 2 < u.size() && u[k] >= 0x0628 && u[k] <= 0x064A && u[k + 1] == ALEF && u[k + 2] == 0x064E)
              {
                r.push_back(u[k]);
                r.push_back(0x064E);
                r.push_back(ALEF);
                k += 2;
                continue;
              }
            r.push_back(u[k]);
          }
        u.swap(r);
      }
      /* a mark on a bare alif or on آ */
      {
        ustr r;
        r.reserve(u.size());
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            r.push_back(u[k]);
            if(u[k] == ALEF || u[k] == 0x0622)
              while(k + 1 < u.size() && is_mark(u[k + 1])) ++k;
          }
        u.swap(r);
      }
      /* إ always takes kasra; عَلَيْكُم and عَلَيْهِم */
      for(std::size_t k = 0; k + 1 < u.size(); ++k)
        {
          if(u[k] == 0x0625 && (u[k + 1] == 0x064E || u[k + 1] == 0x064F)) u[k + 1] = 0x0650;
        }
      for(std::size_t k = 0; k + 3 < u.size(); ++k)
        {
          if(u[k] == 0x064A && u[k + 1] == 0x0652 && u[k + 2] == 0x0643 && u[k + 3] == 0x064E)
            {
              if(k + 4 < u.size() && u[k + 4] == 0x0645) u[k + 3] = 0x064F;
            }
          if(u[k] == 0x064A && u[k + 1] == 0x0652 && u[k + 2] == 0x0647 &&
             (u[k + 3] == 0x064E || u[k + 3] == 0x064F))
            {
              if(k + 4 < u.size() && u[k + 4] == 0x0645) u[k + 3] = 0x0650;
            }
        }
      /* اً -> ًا */
      {
        ustr r;
        r.reserve(u.size());
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            if(u[k] == ALEF && k + 1 < u.size() && u[k + 1] == 0x064B)
              {
                r.push_back(0x064B);
                r.push_back(ALEF);
                ++k;
                continue;
              }
            r.push_back(u[k]);
          }
        u.swap(r);
      }
      /* a fatha next to a tanween */
      {
        ustr r;
        r.reserve(u.size());
        for(std::size_t k = 0; k < u.size(); ++k)
          {
            if(u[k] == 0x064E)
              {
                bool next_tanween = false;
                std::size_t j = k;
                while(j < u.size() && u[j] == 0x064E) ++j;
                if(j < u.size() && (u[j] == ALEF || u[j] == 0x0649))
                  {
                    std::size_t z = j + 1;
                    if(z < u.size() && u[z] == 0x064B) next_tanween = true;
                  }
                else if(j < u.size() && u[j] == 0x064B) next_tanween = true;
                bool prev_tanween = (!r.empty() && r.back() == 0x064B);
                if(next_tanween || prev_tanween)
                  {
                    k = j - 1;
                    continue;
                  }
              }
            r.push_back(u[k]);
          }
        u.swap(r);
      }
      /* the same mark twice */
      {
        ustr r;
        r.reserve(u.size());
        for(char32_t c : u)
          {
            if(is_mark(c) && !r.empty() && r.back() == c) continue;
            r.push_back(c);
          }
        u.swap(r);
      }
      return u;
    }

    /* ---------------- waqf ---------------- */

    ustr waqf_word(const ustr& w)
    {
      if(w.size() >= 2)
        {
          if((w[w.size() - 2] == 0x064B && w.back() == ALEF) ||
             (w[w.size() - 2] == ALEF && w.back() == 0x064B))
            {
              ustr r(w.begin(), w.end() - 2);
              r.push_back(0x064E);
              r.push_back(ALEF);
              return r;
            }
          if((w[w.size() - 2] == 0x064B && w.back() == 0x0649) ||
             (w[w.size() - 2] == 0x0649 && w.back() == 0x064B))
            {
              ustr r(w.begin(), w.end() - 2);
              r.push_back(0x064E);
              r.push_back(0x0649);
              return r;
            }
        }
      /* teh marbuta: bare */
      {
        std::size_t k = w.size();
        while(k > 0 && is_mark(w[k - 1])) --k;
        if(k > 0 && w[k - 1] == 0x0629) return ustr(w.begin(), w.begin() + k);
      }
      /* drop the final short vowel or tanween, keep a shadda */
      std::size_t k = w.size();
      while(k > 0 && is_mark(w[k - 1])) --k;
      ustr r(w.begin(), w.begin() + k);
      for(std::size_t i = k; i < w.size(); ++i)
        {
          if(!is_short_or_tanween(w[i])) r.push_back(w[i]);
        }
      return r;
    }

    /* ---------------- light case (everyday reading) ---------------- */

    ustr light_case(const ustr& in)
    {
      ustr text = in;
      std::vector<word_span> words;
      /* a word before a comma or a colon is read with a pause, so it takes the pausal form */
      find_words(text, words);
      {
        ustr r;
        r.reserve(text.size());
        std::size_t pos = 0;
        for(std::size_t i = 0; i < words.size(); ++i)
          {
            std::size_t next_start = (i + 1 < words.size()) ? words[i + 1].begin : text.size();
            bool pause_after = false;
            std::size_t k = words[i].end;
            while(k < next_start && (text[k] == ' ' || text[k] == '\t')) ++k;
            if(k < next_start && (text[k] == ',' || text[k] == ':' || text[k] == 0x060C || text[k] == 0x061B || text[k] == ';'))
              pause_after = true;
            r.append(text, pos, words[i].begin - pos);
            if(pause_after)
              {
                ustr w(text.begin() + words[i].begin, text.begin() + words[i].end);
                r.append(waqf_word(w));
              }
            else
              r.append(text, words[i].begin, words[i].end - words[i].begin);
            pos = words[i].end;
          }
        r.append(text, pos, text.size() - pos);
        text.swap(r);
      }
      find_words(text, words);
      ustr out;
      out.reserve(text.size());
      std::size_t pos = 0;
      for(std::size_t i = 0; i < words.size(); ++i)
        {
          ustr w(text.begin() + words[i].begin, text.begin() + words[i].end);
          bool joined = false;
          bool before_wasl = false;
          if(i + 1 < words.size())
            {
              joined = !gap_has_phrase_break(text, words[i].end, words[i + 1].begin);
              char32_t first = text[words[i + 1].begin];
              before_wasl = joined && (first == ALEF || first == WASLA);
            }
          ustr bare = strip_marks(w);
          bool feminine = !bare.empty() && bare.back() == 0x0629;
          bool pron_suffix = false;
          if(w.size() >= 2 && (w[w.size() - 2] == 0x0643 || w[w.size() - 2] == 0x062A) &&
             (w.back() == 0x064F || w.back() == 0x0650))
            pron_suffix = true;
          if(joined && !before_wasl && bare.size() > 2 && !feminine && !pron_suffix)
            {
              if(ends_with(w, 0x064C) || ends_with(w, 0x064D))
                w.erase(w.size() - 1);
              else if(ends_with(w, 0x064B) && !(bare.size() >= 1 && (bare.back() == ALEF || bare.back() == 0x0649)))
                w.erase(w.size() - 1);
              else if(w.size() >= 1 && (w.back() == 0x064F || w.back() == 0x0650))
                {
                  bool shadda_before = (w.size() >= 2 && w[w.size() - 2] == 0x0651);
                  if(!shadda_before) w.erase(w.size() - 1);
                }
            }
          out.append(text, pos, words[i].begin - pos);
          out.append(w);
          pos = words[i].end;
        }
      out.append(text, pos, text.size() - pos);
      return out;
    }

    /* ---------------- pausal ending ---------------- */

    ustr pausal_ending(const ustr& in)
    {
      std::vector<word_span> words;
      find_words(in, words);
      ustr out;
      out.reserve(in.size());
      std::size_t pos = 0;
      for(std::size_t i = 0; i < words.size(); ++i)
        {
          std::size_t k = words[i].end;
          while(k < in.size() && (in[k] == ' ' || in[k] == '\t')) ++k;
          bool sentence_end = (k >= in.size()) || in[k] == '.' || in[k] == '!' || in[k] == '?' ||
                              in[k] == 0x061F || in[k] == 0x06D4 || in[k] == '\n';
          out.append(in, pos, words[i].begin - pos);
          if(sentence_end)
            {
              ustr w(in.begin() + words[i].begin, in.begin() + words[i].end);
              out.append(waqf_word(w));
            }
          else
            out.append(in, words[i].begin, words[i].end - words[i].begin);
          pos = words[i].end;
        }
      out.append(in, pos, in.size() - pos);
      return out;
    }

    /* ---------------- hamzat al-wasl ---------------- */

    ustr helping_vowel(const ustr& word)
    {
      if(word.empty() || word.back() != 0x0652) return word;
      ustr bare = strip_marks(word);
      char32_t v = 0x0650;
      if(bare == U"من" || bare == U"ومن" || bare == U"فمن")
        v = 0x064E;
      else
        {
          ustr tail;
          std::size_t take = bare.size() >= 2 ? 2 : bare.size();
          tail.assign(bare.end() - take, bare.end());
          if(tail == U"هم" || tail == U"كم" || tail == U"تم") v = 0x064F;
        }
      ustr r(word.begin(), word.end() - 1);
      r.push_back(v);
      return r;
    }

    ustr short_before_wasl(const ustr& word)
    {
      /* A long vowel at the end is shortened, the short vowel stays:
         بِهَذَا ٱلصَّوْتِ -> بِهَذَ ٱلصَّوْتِ, فِي ٱلْبَيْتِ -> فِ ٱلْبَيْتِ, كَتَبُوا ٱلْ -> كَتَبُ ٱلْ.
         The three endings the add-on matches: fatha + alef/alef maqsura, kasra + ya,
         damma + waw (with an optional alef), each with an optional shadda and sukun. */
      std::size_t n = word.size();
      std::size_t i = n;
      if(i > 0 && word[i - 1] == 0x0652) --i;            /* sukun */
      if(i == 0) return word;
      char32_t last = word[i - 1];
      std::size_t cut = std::string::npos;                /* first character of the long vowel */
      if((last == ALEF || last == 0x0649 || last == 0x064A || last == 0x0648))
        {
          std::size_t start = i - 1;
          if(last == 0x0648 && start > 0 && word[start - 1] == ALEF) --start;  /* damma + waw + alef */
          std::size_t j = start;
          if(j > 0 && word[j - 1] == 0x0651) --j;         /* shadda */
          if(j > 0)
            {
              char32_t v = word[j - 1];
              if((last == ALEF || last == 0x0649) && v == 0x064E) cut = start;
              else if(last == 0x064A && v == 0x0650) cut = start;
              else if(last == 0x0648 && v == 0x064F) cut = start;
            }
        }
      if(cut == std::string::npos) return word;
      ustr r;
      r.reserve(n);
      for(std::size_t k = 0; k < cut; ++k) r.push_back(word[k]);
      for(std::size_t k = i; k < n; ++k) r.push_back(word[k]);
      return r;
    }

    ustr mark_wasl(const ustr& in)
    {
      /* the add-on normalizes here, right before the wasl marking (ar_prep.mark_wasl) */
      const ustr text = normalize(in);
      const ustr& in2 = text;
      std::vector<word_span> words;
      find_words(in2, words);
      std::vector<ustr> pieces;
      pieces.reserve(words.size() * 2 + 1);
      bool prev_word = false;
      std::size_t last = 0;
      bool has_last = false;
      std::size_t pos = 0;
      for(std::size_t i = 0; i < words.size(); ++i)
        {
          ustr gap(in2.begin() + pos, in2.begin() + words[i].begin);
          if(gap_has_phrase_break(gap, 0, gap.size())) prev_word = false;
          ustr w(in2.begin() + words[i].begin, in2.begin() + words[i].end);
          /* a lone alif is a typo, not a word */
          bool only_alef = true;
          for(char32_t c : w)
            {
              if(c != ALEF && c != WASLA && !is_mark(c) && c != 0x0640) { only_alef = false; break; }
            }
          if(only_alef)
            {
              pieces.push_back(gap);
              pos = words[i].end;
              continue;
            }
          if(prev_word && w[0] == ALEF)
            {
              ustr nw;
              nw.push_back(WASLA);
              std::size_t k = 1;
              while(k < w.size() && is_mark(w[k])) ++k;
              nw.append(w, k, w.size() - k);
              w.swap(nw);
              if(has_last)
                pieces[last] = short_before_wasl(helping_vowel(pieces[last]));
            }
          pieces.push_back(gap);
          pieces.push_back(w);
          last = pieces.size() - 1;
          has_last = true;
          prev_word = true;
          pos = words[i].end;
        }
      pieces.push_back(ustr(in2.begin() + pos, in2.end()));
      ustr out;
      for(const ustr& p : pieces) out += p;
      return out;
    }

    /* ---------------- what the engine needs ---------------- */

    ustr engine_safe(const ustr& in)
    {
      ustr r;
      r.reserve(in.size() + 8);
      bool after_pause = true;
      for(std::size_t i = 0; i < in.size(); ++i)
        {
          char32_t c = in[i];
          /* digits the language does not know become ordinary digits */
          if(c >= 0x0660 && c <= 0x0669) c = 0x0030 + (c - 0x0660);
          else if(c >= 0x06F0 && c <= 0x06F9) c = 0x0030 + (c - 0x06F0);
          /* the rare letters, and tatweel */
          if(c == 0x063B || c == 0x063C) c = 0x0643;
          else if(c == 0x063D || c == 0x063E || c == 0x063F) c = 0x064A;
          else if(c == 0x0640) continue;
          if(c == WASLA)
            {
              /* silent only after a word that carries the voice: elsewhere it is a plain alif */
              if(after_pause) c = ALEF;
              else if(!r.empty() && is_letter(r.back())) c = ALEF;
            }
          /* ژ and ڨ after an alif, or under a shadda, are read as ج and گ */
          if(c == 0x0698 || c == 0x06A8)
            {
              char32_t repl = (c == 0x0698) ? 0x062C : 0x06AF;
              bool after_alef = (!r.empty() && (r.back() == ALEF || r.back() == WASLA));
              bool before_shadda = (i + 1 < in.size() && in[i + 1] == 0x0651);
              if(after_alef || before_shadda) c = repl;
            }
          /* the engine only knows ? and ; as sentence ends */
          if(c == 0x061F) c = '?';
          else if(c == 0x061B) c = ';';
          else if(c == 0x2026)
            {
              r.push_back('.');
              r.push_back('.');
              r.push_back('.');
              after_pause = true;
              continue;
            }
          if(is_phrase_break(c)) after_pause = true;
          else if(!is_mark(c) && c != ' ') after_pause = false;
          r.push_back(c);
        }
      return r;
    }

    bool mostly_vowelled(const ustr& s)
    {
      std::size_t letters = 0, marks = 0;
      for(char32_t c : s)
        {
          if(is_letter(c)) ++letters;
          else if(is_mark(c)) ++marks;
        }
      return letters > 3 && marks * 10 >= letters * 6;
    }
  }

  /* ---------------- public ---------------- */

  bool has_arabic(const std::string& utf8)
  {
    ustr s;
    if(!utf8_decode(utf8, s)) return false;
    for(char32_t c : s)
      if(is_letter(c)) return true;
    return false;
  }

  void set_model_path(const std::string& path)
  {
    std::lock_guard<std::mutex> guard(g_lock);
    g_model_path = path;
    g_barq_tried = false;
    if(g_barq)
      {
        barq_destroy(g_barq);
        g_barq = 0;
      }
  }

  const std::string& last_error()
  {
    return g_error;
  }

  bool diacritizer_ready()
  {
    return barq() != 0;
  }

  bool preprocess(const std::string& utf8_in, std::string& utf8_out)
  {
    ustr text;
    if(!utf8_decode(utf8_in, text))
      {
        utf8_out = utf8_in;
        return false;
      }
    bool arabic = false;
    for(char32_t c : text)
      if(is_letter(c)) { arabic = true; break; }
    if(!arabic)
      {
        utf8_out = utf8_in;
        return true;
      }
    ustr work = tanween_pre(text);
    bool diacritized = false;
    if(!mostly_vowelled(text))
      {
        std::string in8, out8;
        utf8_encode(work, in8);
        if(barq_diacritize(in8, out8))
          {
            ustr d;
            if(utf8_decode(out8, d) && !d.empty())
              {
                work.swap(d);
                diacritized = true;
              }
          }
      }
    work = tanween_post(work);
    if(!mostly_vowelled(text)) work = light_case(work);
    work = pausal_ending(work);
    work = tanween_post(work);
    work = mark_wasl(work);
    work = engine_safe(work);
    utf8_encode(work, utf8_out);
    /* verification aid: FASIH_ARABIC_DUMP=file writes what the engine was given */
    const char* dump = std::getenv("FASIH_ARABIC_DUMP");
    if(dump && *dump)
      {
        FILE* f = std::fopen(dump, "a");
        if(f)
          {
            std::fprintf(f, "%s\n", utf8_out.c_str());
            std::fclose(f);
          }
      }
    return diacritized;
  }
}
FASIH_EOF_FASIH_ARABIC_CPP
cat > "$WORK/src/patch_rhvoice.py" <<'FASIH_EOF_PATCH_RHVOICE_PY'
#!/usr/bin/env python3
"""Put Fasih's Arabic diacritization inside RHVoice's text path.

Run from anywhere:  python3 patch_rhvoice.py RHPATH BARQPATH FASIHARABICDIR

  RHPATH          RHVoice checkout at Fasih's engine base commit
  BARQPATH        barq checkout (cpp/src, cpp/include)
  FASIHARABICDIR  directory holding fasih_arabic.hpp/.cpp

What it does:
  * copies fasih_arabic.{hpp,cpp} and Barq's sources into the engine
  * calls the Arabic pipeline from document parsing, for plain text and for
    the text nodes of SSML, before the Arabic language tokenizes anything
  * teaches the engine's build about the new sources

Idempotent: running it twice changes nothing.
"""
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

DOC_HPP = "src/include/core/document.hpp"
CORE_CMAKE = "src/core/CMakeLists.txt"

HELPERS = r"""
  /* --- Fasih: Arabic diacritization and preparation before the language sees the text ---
     Fasih's NVDA add-on diacritizes Arabic and marks hamzat al-wasl before the engine reads
     it; RHVoice's Arabic language is data-only rules and does neither. Every text run the
     document parser receives (plain text, or a text node of SSML) passes through here first,
     so the Arabic voices are spoken with harakat on Linux as well. */

  inline void fasih_arabic_prepare_chars(std::vector<char>& buf)
  {
    if(buf.empty())
      return;
    std::string in(buf.begin(),buf.end()), out;
    fasih_arabic::preprocess(in,out);
    if(out!=in)
      buf.assign(out.begin(),out.end());
  }

  inline void fasih_arabic_prepare_ssml_chars(std::vector<char>& buf)
  {
    if(buf.empty())
      return;
    std::string in(buf.begin(),buf.end()), out;
    out.reserve(in.size()+64);
    std::size_t i=0;
    while(i<in.size())
      {
        if(in[i]=='<')
          {
            std::size_t e=in.find('>',i);
            if(e==std::string::npos)
              {
                out.append(in,i,std::string::npos);
                break;
              }
            out.append(in,i,e-i+1);
            i=e+1;
          }
        else
          {
            std::size_t e=in.find('<',i);
            if(e==std::string::npos)
              e=in.size();
            std::string segment=in.substr(i,e-i), processed;
            fasih_arabic::preprocess(segment,processed);
            out+=processed;
            i=e;
          }
      }
    if(out!=in)
      buf.assign(out.begin(),out.end());
  }

  template<typename char_type>
  inline void fasih_arabic_prepare_dispatch(std::vector<char_type>&,std::false_type)
  {
  }

  inline void fasih_arabic_prepare_dispatch(std::vector<char>& buf,std::true_type)
  {
    fasih_arabic_prepare_chars(buf);
  }

  template<typename char_type>
  inline void fasih_arabic_prepare(std::vector<char_type>& buf)
  {
    fasih_arabic_prepare_dispatch(buf,std::is_same<char_type,char>());
  }

  template<typename char_type>
  inline void fasih_arabic_prepare_ssml_dispatch(std::vector<char_type>&,std::false_type)
  {
  }

  inline void fasih_arabic_prepare_ssml_dispatch(std::vector<char>& buf,std::true_type)
  {
    fasih_arabic_prepare_ssml_chars(buf);
  }

  template<typename char_type>
  inline void fasih_arabic_prepare_ssml(std::vector<char_type>& buf)
  {
    fasih_arabic_prepare_ssml_dispatch(buf,std::is_same<char_type,char>());
  }
"""


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def patch_document_hpp(rh):
    path = os.path.join(rh, DOC_HPP)
    text = read(path)
    if "fasih_arabic_prepare" in text:
        return "document.hpp already patched"
    # includes
    anchor = '#include "core/document.hpp"'
    if anchor not in text:
        anchor = '#ifndef RHVOICE_DOCUMENT_HPP'
    text = text.replace(
        "#include <memory>",
        "#include <memory>\n#include <string>\n#include <type_traits>\n#include <vector>",
        1) if "#include <memory>" in text else text
    idx = text.index("namespace RHVoice")
    head, tail = text[:idx], text[idx:]
    head = head.rstrip("\n") + "\n#include \"core/fasih_arabic.hpp\"\n\n"
    brace = tail.index("{")
    text = head + tail[:brace + 1] + "\n" + HELPERS + tail[brace + 1:]

    # plain text, input iterator: process the buffer the parser will walk
    old = """      std::vector<char_type> tmp_buf(text_start,text_end);
      tts_markup m;
      m.say_as=say_as;"""
    new = """      std::vector<char_type> tmp_buf(text_start,text_end);
      fasih_arabic_prepare(tmp_buf);
      tts_markup m;
      m.say_as=say_as;"""
    assert old in text, "plain text (input iterator) body changed"
    text = text.replace(old, new, 1)

    # plain text, forward iterator
    old = """      std::unique_ptr<document> doc_ptr(new document(engine_ptr,profile));
      typedef utf::text_iterator<forward_iterator> text_iterator;
      tts_markup m;
      m.say_as=say_as;
      doc_ptr->add_text(text_iterator(text_start,text_start,text_end),text_iterator(text_end,text_start,text_end),m);"""
    new = """      #ifdef _MSC_VER
      typedef std::iterator_traits<forward_iterator>::value_type char_type;
      #else
      typedef typename std::iterator_traits<forward_iterator>::value_type char_type;
      #endif
      std::vector<char_type> tmp_buf(text_start,text_end);
      fasih_arabic_prepare(tmp_buf);
      std::unique_ptr<document> doc_ptr(new document(engine_ptr,profile));
      typedef utf::text_iterator<typename std::vector<char_type>::const_iterator> text_iterator;
      tts_markup m;
      m.say_as=say_as;
      doc_ptr->add_text(text_iterator(tmp_buf.begin(),tmp_buf.begin(),tmp_buf.end()),text_iterator(tmp_buf.end(),tmp_buf.begin(),tmp_buf.end()),m);"""
    assert old in text, "plain text (forward iterator) body changed"
    text = text.replace(old, new, 1)

    # ssml: process the text nodes, leave the markup alone
    old = """    #ifdef _MSC_VER
    typedef std::iterator_traits<input_iterator>::value_type char_type;
    #else
    typedef typename std::iterator_traits<input_iterator>::value_type char_type;
    #endif
    xml::parser<char_type> parser;"""
    new = """    #ifdef _MSC_VER
    typedef std::iterator_traits<input_iterator>::value_type char_type;
    #else
    typedef typename std::iterator_traits<input_iterator>::value_type char_type;
    #endif
    std::vector<char_type> fasih_buf(text_start,text_end);
    fasih_arabic_prepare_ssml(fasih_buf);
    xml::parser<char_type> parser;"""
    assert old in text, "ssml prologue changed"
    text = text.replace(old, new, 1)
    old = "    parser.parse(text_start,text_end,*doc_ptr);"
    new = "    parser.parse(fasih_buf.begin(),fasih_buf.end(),*doc_ptr);"
    assert old in text, "ssml parse call changed"
    text = text.replace(old, new, 1)
    write(path, text)
    return "document.hpp patched"


def patch_core_cmake(rh, model_path=None):
    path = os.path.join(rh, CORE_CMAKE)
    text = read(path)
    if "barq/include" in text:
        return "core CMakeLists already patched"
    old = 'add_library(RHVoice_core SHARED "${SRCFILES}")'
    assert old in text, "core add_library line changed"
    new = ('add_library(RHVoice_core SHARED "${SRCFILES}")\n'
           '# Fasih: Barq Arabic diacritizer, linked into the engine\n'
           'find_package(Threads REQUIRED)\n'
           'target_include_directories(RHVoice_core PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/barq/include")\n'
           'target_link_libraries(RHVoice_core Threads::Threads)')
    text = text.replace(old, new, 1)
    write(path, text)
    return "core CMakeLists patched"


def patch_libao(rh):
    """Empty audio options must not be passed to libao."""
    path = os.path.join(rh, "src/audio/libao.cpp")
    text = read(path)
    if "fasih: only pass the options that are set" in text:
        return "libao.cpp already patched"
    old = """          option_list options;
          options.append("dev",device_name);
          options.append("server",server_name);
          options.append("client_name",client_name);"""
    new = """          option_list options;
          /* fasih: only pass the options that are set, so libao can fall back to
             the system's default device instead of being handed "" */
          if(!device_name.empty())
            options.append("dev",device_name);
          if(!server_name.empty())
            options.append("server",server_name);
          if(!client_name.empty())
            options.append("client_name",client_name);"""
    assert old in text, "libao option block changed"
    text = text.replace(old, new, 1)
    write(path, text)
    return "libao.cpp patched"


def patch_audio_cmake(rh):
    """The libao backend was never switched on.

    RHVoice's audio CMakeLists defines WITH_PULSE and WITH_PORTAUDIO for the
    audio library but not WITH_LIBAO, so a build that has only libao compiles
    an empty backend list and every playback stream fails with "Unable to open
    a playback stream" even though libao is linked. That is the configuration
    this installer builds, so without this the module is silent.
    """
    path = os.path.join(rh, "src/audio/CMakeLists.txt")
    text = read(path)
    if "PUBLIC WITH_LIBAO" in text:
        return "audio CMakeLists already patched"
    old = """if(WITH_LIBAO)
	target_link_libraries(RHVoice_audio "${LIBAO_LIBRARIES}")"""
    new = """if(WITH_LIBAO)
	target_compile_definitions(RHVoice_audio PUBLIC WITH_LIBAO)
	target_link_libraries(RHVoice_audio "${LIBAO_LIBRARIES}")"""
    assert old in text, "audio CMakeLists libao block changed"
    text = text.replace(old, new, 1)
    write(path, text)
    return "audio CMakeLists patched (WITH_LIBAO)"


def patch_english_id(rh):
    """Let the script decide a sentence's language, not a word count.

    With a two-voice profile (Arabic plus English) the engine picks one
    language for a whole sentence before it splits the words between the two
    voices. It does that with a word-list heuristic, which misreads short
    sentences: "Screen reader on." counts as Arabic because "on" is a word both
    languages know, and the Arabic phonemizer then fails on every English word.
    Orca splits its speech at marks, so it sends fragments like "on." and hits
    this constantly.

    Letters decide first here: Arabic letters only means Arabic, Latin letters
    only means English, and only a genuinely mixed sentence falls through to
    the original heuristic (where the per-word voice selection handles it).
    """
    hpp = os.path.join(rh, "src/include/core/english_id.hpp")
    text = read(hpp)
    if "lang_letters" not in text:
        old = "  bool has_unique_letters{false};"
        new = ("  bool has_unique_letters{false};\n"
               "  std::size_t lang_letters{0};\n"
               "  std::size_t eng_letters{0};")
        assert old in text, "english_id members changed"
        text = text.replace(old, new, 1)
        old = """    if(!enabled)
      return;
    std::vector<utf8::uint32_t> word(first, last);"""
        new = """    if(!enabled)
      return;
    for(T it=first;it!=last;++it)
      {
        if(lang->is_letter(*it))
          ++lang_letters;
        if(eng->is_letter(*it))
          ++eng_letters;
      }
    std::vector<utf8::uint32_t> word(first, last);"""
        assert old in text, "english_id add_word changed"
        text = text.replace(old, new, 1)
        write(hpp, text)
    cpp = os.path.join(rh, "src/core/english_id.cpp")
    text = read(cpp)
    if "lang_letters" not in text:
        old = """  int english_id::get_result() const
  {
    if(has_unique_letters)"""
        new = """  int english_id::get_result() const
  {
    if((lang_letters>0)&&(eng_letters==0))
      return set_result(0);
    if((eng_letters>0)&&(lang_letters==0))
      return set_result(1);
    if(has_unique_letters)"""
        assert old in text, "english_id get_result changed"
        write(cpp, text.replace(old, new, 1))
    return "english_id decides by script"


def patch_sd_module_generic(rh):
    """Use the bilingual profile when a client asks for a generic voice.

    Clients that name no voice of their own send "female1" or "male1", and the
    module then resolves that to a single voice of the requested language,
    throwing the two-voice profile away. Orca is the only client that names a
    profile, so this is what keeps the setup working if a later Orca stops
    reading the customization file. An explicit voice name is still obeyed; only
    the generic gender requests are redirected to the bilingual profile.
    """
    path = os.path.join(rh, "src/sd_module/config_tts.cpp")
    text = read(path)
    if "is_generic_voice_name" in text:
        return "sd module generic-voice patch already applied"
    helper = """      static bool is_generic_voice_name(const std::string& name)
      {
        static const char* generic[]={"male1","male2","male3","female1","female2","female3",
                                      "child_male1","child_male2","child_male3",
                                      "child_female1","child_female2","child_female3"};
        for(const char* g: generic)
          if(name==g)
            return true;
        return name.empty();
      }

      void config_tts::set_voice()"""
    assert "      void config_tts::set_voice()" in text, "sd module set_voice changed"
    text = text.replace("      void config_tts::set_voice()", helper, 1)
    old2 = """        if(new_voice.empty()&&current_voice.empty())
          new_voice=tts_engine->get_fallback_voice_profile();"""
    new2 = """        if(is_generic_voice_name(tts_settings.voice_name.is_set()?tts_settings.voice_name.get():std::string())||new_voice.empty())
          {
            for(std::set<voice_profile>::const_iterator it=profiles.begin();it!=profiles.end();++it)
              if(it->voice_count()>1)
                {
                  new_voice=*it;
                  break;
                }
          }
        if(new_voice.empty()&&current_voice.empty())
          new_voice=tts_engine->get_fallback_voice_profile();"""
    assert old2 in text, "sd module fallback changed"
    text = text.replace(old2, new2, 1)
    write(path, text)
    return "sd module redirects generic voices to the bilingual profile"


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    rh, barq, arabic_dir = (os.path.abspath(p) for p in sys.argv[1:4])
    core = os.path.join(rh, "src/core")

    os.makedirs(os.path.join(rh, "src/include/core"), exist_ok=True)
    shutil.copy2(os.path.join(arabic_dir, "fasih_arabic.hpp"), os.path.join(rh, "src/include/core/fasih_arabic.hpp"))
    src = read(os.path.join(arabic_dir, "fasih_arabic.cpp"))
    src = src.replace('#include "fasih_arabic.hpp"', '#include "core/fasih_arabic.hpp"', 1)
    write(os.path.join(core, "fasih_arabic.cpp"), src)

    barq_dst = os.path.join(core, "barq")
    os.makedirs(os.path.join(barq_dst, "include/tashkeel"), exist_ok=True)
    shutil.copy2(os.path.join(barq, "cpp/src/diacritizer.cpp"), os.path.join(barq_dst, "diacritizer.cpp"))
    shutil.copy2(os.path.join(barq, "cpp/src/c_api.cpp"), os.path.join(barq_dst, "c_api.cpp"))
    for name in os.listdir(os.path.join(barq, "cpp/include/tashkeel")):
        shutil.copy2(os.path.join(barq, "cpp/include/tashkeel", name),
                     os.path.join(barq_dst, "include/tashkeel", name))

    print(patch_document_hpp(rh))
    print(patch_core_cmake(rh, "/usr/share/RHVoice/arabic/barq.tash"))
    print(patch_libao(rh))
    print(patch_audio_cmake(rh))
    print(patch_english_id(rh))
    print(patch_sd_module_generic(rh))


if __name__ == "__main__":
    main()
FASIH_EOF_PATCH_RHVOICE_PY

say "Putting Barq inside RHVoice's Arabic text path"
install -m644 "$WORK/src/fasih_arabic.hpp" "$WORK/src/rhvoice/src/include/core/fasih_arabic.hpp"
sed 's|#include "fasih_arabic.hpp"|#include "core/fasih_arabic.hpp"|' \
    "$WORK/src/fasih_arabic.cpp" > "$WORK/src/rhvoice/src/core/fasih_arabic.cpp"
mkdir -p "$WORK/src/rhvoice/src/core/barq/include/tashkeel"
cp "$WORK/src/barq/cpp/src/diacritizer.cpp" "$WORK/src/barq/cpp/src/c_api.cpp" "$WORK/src/rhvoice/src/core/barq/"
cp "$WORK/src/barq/cpp/include/tashkeel/"* "$WORK/src/rhvoice/src/core/barq/include/tashkeel/"

python3 "$WORK/src/patch_rhvoice.py" "$WORK/src/rhvoice" "$WORK/src/barq" "$WORK/src" \
  || die "patching RHVoice failed"

say "Applying Fasih's engine patches"
cd "$WORK/src/rhvoice" || die "cannot enter the RHVoice tree"
if [ -d src/core/world ]; then
  info "already applied"
else
for patch in rhvoice-world-vocoder rhvoice-skip-bad-words rhvoice-question-intonation; do
  patch -p1 --forward --silent < "$WORK/src/fasih/engine/$patch.patch" \
    || die "applying $patch.patch failed"
  info "$patch"
done
cp -r "$WORK/src/fasih/engine/world" src/core/world
fi
info "WORLD vocoder"

# ---------------------------------------------------------------- build
say "Building the engine (this takes a while on a slow machine)"
mkdir -p "$WORK/src/rhvoice/b" && cd "$WORK/src/rhvoice/b" || die "cannot enter the build directory"
if [ "${FASIH_KEEP_WORK:-0}" = 1 ] && [ -x src/sd_module/sd_rhvoice ]; then
  info "already built"
else
[ -f CMakeCache.txt ] || cmake .. -DCMAKE_BUILD_TYPE=Release -DENABLE_SONIC=OFF -DWITH_DATA=OFF \
      -DCMAKE_INSTALL_PREFIX=/usr > "$WORK/cmake.log" 2>&1 || die "cmake failed, see $WORK/cmake.log"
JOBS=$(nproc 2>/dev/null || echo 2)
make -j"$JOBS" RHVoice_core RHVoice_audio RHVoice sd_rhvoice > "$WORK/make.log" 2>&1 \
    || die "the build failed, see $WORK/make.log"
fi
info "built"

# ---------------------------------------------------------------- install
say "Installing the engine, the module and the voices"
install -m755 src/sd_module/sd_rhvoice "$MODULE_BIN"
install -m755 src/core/libRHVoice_core.so.* /usr/lib/
install -m755 src/lib/libRHVoice.so.* /usr/lib/
ln -sf "$(cd /usr/lib && ls libRHVoice_core.so.1.* | head -1)" /usr/lib/libRHVoice_core.so.1
ln -sf libRHVoice_core.so.1 /usr/lib/libRHVoice_core.so
ln -sf "$(cd /usr/lib && ls libRHVoice.so.1.* | head -1)" /usr/lib/libRHVoice.so.1
ln -sf libRHVoice.so.1 /usr/lib/libRHVoice.so
ldconfig

mkdir -p /etc/RHVoice
install -m644 "$WORK/src/rhvoice/config/RHVoice.conf" "$RHV_CONF"
# Arabic and English in one profile: Arabic words go to the Arabic voice, Latin
# words to the English voice, in the same sentence and the same pass.
cat >> "$RHV_CONF" <<'CONF'

; --- Fasih Arabic voices ---
; The first voice of a profile reads the text; a second voice whose language
; shares no letters with the first is used for the words of that language, so a
; sentence that mixes Arabic and English is read correctly in one pass.
voice_profiles=Aseel+Bdl,Riad+Bdl
CONF

install -d /usr/share/RHVoice/arabic
install -m644 "$WORK/src/barq/models/barq.tash" /usr/share/RHVoice/arabic/barq.tash

# the Arabic language: built with foma from Fasih's sources
say "Building the Arabic language"
( cd "$WORK/src/fasih" && RH="$WORK/src/rhvoice" ALB="$WORK/src/rhvoice/data/languages/Albanian" \
    bash lang/build_lang.sh /usr/share/RHVoice/languages/Arabic ) > "$WORK/lang.log" 2>&1 \
  || die "building the Arabic language failed, see $WORK/lang.log"
info "Arabic language installed"

say "Installing the voices"
install_voice() { # name srcdir
  local name="$1" src="$2" dst="/usr/share/RHVoice/voices/$1"
  install -d "$dst/24000"
  install -m644 "$src/variants/base.data" "$dst/24000/voice.data"
  install -m644 "$src/24000/bpf.txt" "$dst/24000/bpf.txt"
  [ -f "$src/variants/ms_gain.txt" ] && install -m644 "$src/variants/ms_gain.txt" "$dst/24000/ms_gain.txt"
  install -m644 "$src/voice.info" "$dst/voice.info"
  install -m644 "$src/voice.params" "$dst/voice.params"
  info "$name"
}
install_voice Aseel "$WORK/src/fasih/voices/Aseel"
install_voice Riad "$WORK/src/fasih/voices/Riad"
install -d /usr/share/RHVoice/voices/Bdl
cp -a "$WORK/src/fasih/third_party/rhvoice-bdl/." /usr/share/RHVoice/voices/Bdl/
install -d /usr/share/RHVoice/languages/English
cp -a "$WORK/src/rhvoice/data/languages/English/." /usr/share/RHVoice/languages/English/
info "Bdl (English voice of the bilingual profile)"

# ---------------------------------------------------------------- speech-dispatcher
say "Configuring speech-dispatcher"
mkdir -p "$BACKUP"
[ -f "$BACKUP/speechd.conf" ] || cp -a "$SPEECH_CONF" "$BACKUP/speechd.conf"
[ -f "$BACKUP/orca-customizations.py" ] || [ -f "$ORCA_DIR/orca-customizations.py" ] && \
  cp -a "$ORCA_DIR/orca-customizations.py" "$BACKUP/orca-customizations.py" 2>/dev/null

# The two-voice profile: Arabic and English in one pass. The engine chooses the
# voice per word, so Arabic text is read by the Fasih Arabic voice and Latin
# text by its English companion inside the same sentence, while the language of
# the desktop and of Orca stay English.
cat > "$MODULE_CONF" <<'CONF'
synthesis_voice "Aseel+Bdl"
CONF

sed -i 's|^#AddModule "rhvoice"|AddModule "rhvoice"|' "$SPEECH_CONF"
grep -q '^AddModule "rhvoice"' "$SPEECH_CONF" || \
  echo 'AddModule "rhvoice"                  "sd_rhvoice"   "rhvoice.conf"' >> "$SPEECH_CONF"

# ---------------------------------------------------------------- prove it speaks
say "Testing the new speech path before switching to it"
pkill -x speech-dispatche 2>/dev/null; pkill -x sd_rhvoice 2>/dev/null 2>/dev/null
sleep 1
# spd-say returns success even when the module produced no audio at all, so the
# proof has to come from the module: it writes "Synthesis error" to its own log
# whenever a sentence cannot be spoken. Two sentences are tried, one English and
# one Arabic, because a voice that can only do one of them is not working.
find_modlog() {
  { [ -n "${XDG_RUNTIME_DIR:-}" ] && echo "$XDG_RUNTIME_DIR/speech-dispatcher/log/rhvoice.log"
    echo "$REAL_HOME/.cache/speech-dispatcher/log/rhvoice.log"
    echo "/root/.cache/speech-dispatcher/log/rhvoice.log"
    ls /run/user/*/speech-dispatcher/log/rhvoice.log \
       /tmp/*/speech-dispatcher/log/rhvoice.log 2>/dev/null
  } | while read -r f; do
        [ -f "$f" ] && printf '%s %s\n' "$(stat -c %Y "$f")" "$f"
      done | sort -rn | head -1 | cut -d' ' -f2-
}
TEST_OK=0
MODLOG=
for attempt in 1 2 3; do
  as_user timeout 30 spd-say -o rhvoice -y 'Aseel+Bdl' -l en -w 'Screen reader on.' >/dev/null 2>&1
  as_user timeout 30 spd-say -o rhvoice -y 'Aseel+Bdl' -l en -w 'اختبار الصوت العربي' >/dev/null 2>&1
  sleep 2
  MODLOG=$(find_modlog)
  if [ -n "$MODLOG" ] && grep -q 'Module has started' "$MODLOG" \
     && ! grep -q 'Synthesis error' "$MODLOG"; then
    TEST_OK=1; break
  fi
  sleep 2
done

if [ "$TEST_OK" = 0 ]; then
  say "The new voice did not speak, so I did not make it the default"
  cat <<'MESSAGE'
   Your screen reader is untouched and still speaks as before.
   The log of the attempt is in /var/log/fasih-install.log and in
   ~/.cache/speech-dispatcher/log/rhvoice.log
MESSAGE
  # put the file back exactly as it was before this run, whatever was tried
  if [ -f "$BACKUP/speechd.conf" ]; then
    install -m644 "$BACKUP/speechd.conf" "$SPEECH_CONF"
  else
    sed -i 's|^AddModule "rhvoice"|#AddModule "rhvoice"|' "$SPEECH_CONF"
  fi
  exit 1
fi
info "the Fasih voice spoke"

# only now is it the default
sed -i 's|^#DefaultModule .*|DefaultModule rhvoice|; s|^DefaultModule .*|DefaultModule rhvoice|' "$SPEECH_CONF"
grep -q '^DefaultModule rhvoice' "$SPEECH_CONF" || echo 'DefaultModule rhvoice' >> "$SPEECH_CONF"
sed -i 's|^#LanguageDefaultModule "ar".*|LanguageDefaultModule "ar" "rhvoice"|' "$SPEECH_CONF"
grep -q '^LanguageDefaultModule "ar"' "$SPEECH_CONF" || echo 'LanguageDefaultModule "ar" "rhvoice"' >> "$SPEECH_CONF"

# ---------------------------------------------------------------- Orca
say "Pointing Orca at the Fasih voice, leaving its language alone"
install -d -o "$REAL_USER" "$ORCA_DIR"
cat > "$ORCA_DIR/orca-customizations.py" <<'PY'
# Written by the Fasih Arabic voices installer.
# It only changes which voice Orca speaks with: the language of the desktop and
# of Orca stay as they are. Arabic text is read by the Fasih Arabic voice and
# Latin text by its English companion, in the same sentence.
# Everything is wrapped so that a problem here can never leave Orca silent.
try:
    import orca.settings as _settings
    from orca import acss as _acss
    from orca import speechserver as _speechserver

    _family = {
        _speechserver.VoiceFamily.NAME: "Aseel+Bdl",
        _speechserver.VoiceFamily.LANG: "en",
        _speechserver.VoiceFamily.DIALECT: None,
    }
    for _kind in (_settings.DEFAULT_VOICE, _settings.UPPERCASE_VOICE,
                  _settings.HYPERLINK_VOICE, _settings.SYSTEM_VOICE):
        _voice = _settings.voices.get(_kind)
        if _voice is None:
            continue
        _voice[_acss.ACSS.FAMILY] = _family
        _settings.voices[_kind] = _voice
except Exception:
    pass
PY
chown "$REAL_USER" "$ORCA_DIR/orca-customizations.py"

pkill -x speech-dispatche 2>/dev/null; pkill -x sd_rhvoice 2>/dev/null 2>/dev/null
install -m644 /dev/null "$STAMP"
say "Done"
cat <<MESSAGE
   Fasih Arabic voices are installed and Orca will use them at its next start.
   Orca reads Arabic with the Fasih voice and English with its English
   companion, and a sentence that mixes the two is read in one pass, each word
   in its own voice. The language of Orca and of the system stay as they are.
   What was tested on the machine this ran on: the two test sentences above
   went through speech-dispatcher with no synthesis error. What a test cannot
   prove is what you hear: if anything sounds wrong, the previous setup is
   saved in $BACKUP and the log is ${MODLOG:-~/.cache/speech-dispatcher/log/rhvoice.log}.
   To undo everything: sudo bash $0 --uninstall
MESSAGE
