# Fasih Arabic voices for Orca on Linux

One command installs RHVoice with Fasih's Arabic voices and makes Orca speak
with them on Accessible Coconut 2024 (Ubuntu MATE 22.04) and on Ubuntu 22.04 or
newer, including 24.04 and 26.04.

The hard part is not the voices: RHVoice already runs on Linux, but its Arabic
language is data-only rules that expect diacritized (vowelled) text. Fasih's
NVDA add-on diacritizes before speaking; nothing did that on Linux, so the
Arabic voices mispronounced a great deal. This project puts Barq, PlanetBlindTech's
diacritizer, inside RHVoice's own text path, so every text run the engine
receives is diacritized and prepared before the Arabic language reads it.

## Install

One line, in a terminal:

```
curl -fsSL https://raw.githubusercontent.com/untold-egypt/fasih-linux/main/install.sh -o /tmp/fasih-install.sh && sudo bash /tmp/fasih-install.sh
```

It downloads the script to /tmp first and only runs it if the download finished,
so a cut connection cannot run half a script. Do not pipe it into bash: the
script re-runs itself through sudo, and a pipe breaks that. If the file is
already on the machine, `sudo bash install.sh` is the same thing.

It needs the network once, to fetch and build the sources, and about 4 GB of
free space in /usr. Nothing it does costs money.

What it does:

1. checks the base (Ubuntu 22.04 or newer) and the speech-dispatcher version,
   and stops with a clear message on anything older;
2. installs the build tools it needs;
3. downloads RHVoice at the commit Fasih's engine is based on, Fasih itself,
   Barq, and the small extra data RHVoice needs;
4. puts Barq's diacritization inside the engine's Arabic text path and applies
   Fasih's engine patches (WORLD vocoder and two smaller ones);
5. builds the engine, the speech-dispatcher module and the Arabic language, and
   installs them with the Arabic voices Aseel and Riad;
6. writes the speech-dispatcher configuration;
7. **tests the new voice before using it**: it speaks a sentence through the
   new path and only if that works does it make RHVoice the default and point
   Orca at it.

If the test fails, it takes the module back out of speech-dispatcher's
configuration and leaves Orca completely untouched, so the screen reader keeps
working exactly as before. The reason is written to /var/log/fasih-install.log
and to ~/.cache/speech-dispatcher/log/rhvoice.log.

Orca's language is never changed. The desktop and Orca stay in whatever language
they were; only the voice changes.

## Undo

```
curl -fsSL https://raw.githubusercontent.com/untold-egypt/fasih-linux/main/install.sh -o /tmp/fasih-install.sh && sudo bash /tmp/fasih-install.sh --uninstall
```

Removes the module, the voices and the language data, restores
speech-dispatcher's configuration from the backup it took, and puts Orca's
settings back.

## Check first

```
curl -fsSL https://raw.githubusercontent.com/untold-egypt/fasih-linux/main/install.sh -o /tmp/fasih-install.sh && sudo bash /tmp/fasih-install.sh --check
```

Reports the distribution, the speech-dispatcher version and the free space, and
changes nothing.

## What is included

* `fasih-orca-install.sh` - the whole installer, self-contained. The C++ that
  does the Arabic text processing is embedded in it.
* Fasih's Arabic processing, ported to C++ and checked against the add-on's own
  Python pipeline (identical output on a test corpus): normalization, Barq
  diacritization, the add-on's post-diacritization fixes, the everyday (light
  case) reading, the pausal ending, and hamzat al-wasl marking.
* A fix for an upstream RHVoice defect: its audio CMakeLists never defines
  `WITH_LIBAO`, so a build with libao and no PulseAudio development files
  compiles an empty backend list and every playback stream fails. Without the
  fix the module is silent even though it looks installed.

## Limits

* Diacritization uses Barq alone. Fasih's default is Rawi + Barq; Rawi needs
  numpy and onnxruntime, which this does not ship. Barq is the faster of the two
  and, by its author's measurements, makes fewer mistakes on modern text.
* The add-on's pronunciation dictionary, emoji names, number spelling and pause
  model are not ported. RHVoice's own Arabic rules read digits.
* Arabic and Latin in one pass works: the two-voice profile `Aseel+Bdl` in
  `/etc/RHVoice/RHVoice.conf` puts the Fasih Arabic voice and its English
  companion in one profile, and the engine picks the voice word by word. A
  sentence that mixes the two is read straight through, each word in the voice
  that fits it, and the desktop and Orca stay in English. Making that reliable
  needed one engine patch: the sentence-language choice now goes by script
  (Arabic letters or Latin letters) instead of by a word count, because Orca
  sends short fragments and the old count read "on." as Arabic and dropped the
  whole sentence.
* Ubuntu 22.04 or newer is required and anything older is refused rather than
  half-installed. Tested end to end on 22.04, 24.04 and 26.04; other Ubuntu
  derivatives are accepted when they report their Ubuntu base.
* The voice choice does not depend on any Orca internal. Orca 42 and 46 are
  pointed at the two-voice profile through their customization file, and for
  every other client, including Orca 50 which moved its settings to GSettings,
  the speech-dispatcher module itself sends a generic voice request to the
  bilingual profile. An explicitly named voice is still obeyed.

## Licences

RHVoice is LGPL-2.1, Fasih is GPL-3.0, Barq is GPL-3.0. The voices carry their
own licences from their authors.
