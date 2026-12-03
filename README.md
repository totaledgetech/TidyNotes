# TidyNotes

A small personal knowledge engine for Windows. Copy text from anywhere (a long Reddit thread, a docs page, a terminal), press a hotkey, and a **local** language model boils it down to the durable parts and suggests a topic, which you can keep or change. A second hotkey files those into your notes. Nothing leaves your machine.

![How TidyNotes works: Win+; distills the clipboard into the inbox and asks for the topic, Win+Z files it into your notes, and notes finds it again](assets/tidynotes-flow.drawio.png)

- **Local and private.** Runs on [Ollama](https://ollama.com). Defaults to a 4B model (`gemma3:4b`) that works on a laptop; a bigger model is optional.
- **You have the last word.** Each capture asks what it is about, with the AI's suggestion filled in; press Enter to accept it.
- **Plain markdown.** Your notes are ordinary `.md` files you can read, edit and back up however you like.
- **Search by meaning.** Ask in your own words (`notes -s how do I undo a commit`) and find the right section even when it shares no words with your question.
- **Never loses text.** If the model or Ollama fails, your original text is kept and retried later.
- **PowerShell 7, plus AutoHotkey for the hotkeys.** No WSL, no Python, nothing for you to build.

> **The `notes` and `editnote` commands work in PowerShell 7 only.** Windows also ships the older **Windows PowerShell 5.1**, and that is often what opens when you click a "PowerShell" icon. See [Open the right PowerShell](#open-the-right-powershell).

## Install

You need Windows 10/11, [winget](https://learn.microsoft.com/windows/package-manager/winget/) (included with current Windows) and the code: clone it with Git (`winget install Git.Git`), or on GitHub choose **Code > Download ZIP** and unzip it (see [Where everything lives](#where-everything-lives)). The installer runs from the built-in Windows PowerShell and installs PowerShell 7 itself if it is missing.

```powershell
git clone https://github.com/totaledgetech/TidyNotes.git
cd TidyNotes
.\install.ps1
```

If PowerShell blocks the script: `powershell -ExecutionPolicy Bypass -File .\install.ps1`

The installer downloads third-party software and AI models, each under its own licence; see [Third-party software and models](#third-party-software-and-models).

The installer asks where your notes should live, then:

1. installs what is missing: **Ollama**, **AutoHotkey v2**, **glow** (and the **BurntToast** module for notifications); `-InstallNeovim` adds Neovim
2. creates your notes folder and saves the location
3. starts Ollama and pulls the models: the chat model, and the small `nomic-embed-text` model (about 274 MB) that powers search by meaning
4. adds one block to your PowerShell profile (`notes`, `editnote`, tab completion)
5. starts the hotkeys now and at every logon

On a new computer the install can take several minutes, mostly downloading (Ollama and the models are several GB). Each slow step says **please wait**; the screen may sit still while it works.

It is safe to run again, and nothing is changed that is already right.

### Open the right PowerShell

When the installer finishes, **open a new PowerShell 7 window** to use `notes` and `editnote`:

| | Use this | Not this |
|---|---|---|
| Start menu name | **PowerShell 7** | **Windows PowerShell** |
| Command | `pwsh` | `powershell` |
| `$PSVersionTable.PSVersion` shows | 7.x | 5.1 |

If you are already in a Windows PowerShell window, type `pwsh` and press Enter. If you use Windows Terminal, you can make PowerShell 7 the default under **Settings > Startup > Default profile** (choose **PowerShell**, not **Windows PowerShell**). The installer itself can be started from either, and the **Win + ;** and **Win + Z** hotkeys work no matter which one you have open.

### Where everything lives

| What | Where |
|---|---|
| The TidyNotes program (scripts, module, hotkeys) | The folder you cloned or unzipped it to. It **runs from there**; nothing is copied elsewhere. |
| Your notes and `inbox.md` | The notes folder you chose (default `Documents\Notes`). It is created if it does not exist; the drive must exist. |
| Your settings and the search index | `%APPDATA%\TidyNotes` |
| What makes `notes` available | A marked block in your PowerShell 7 profile |
| What starts the hotkeys at logon | A shortcut in your Startup folder |

So pick a permanent place for the program folder before installing (not `Downloads` or a temporary folder).

**Downloaded as a ZIP instead of cloning?** Windows marks downloaded files as coming from the internet, and PowerShell 7 will not load them. The installer notices and asks to unblock TidyNotes' own files (`-Yes` agrees for you). To do it by hand, run this inside the unzipped folder, then open a new PowerShell 7 window:

```powershell
Get-ChildItem -Recurse | Unblock-File
```

```powershell
.\install.ps1 -WhatIf                  # preview, change nothing
.\install.ps1 -Yes                     # accept all defaults, no questions
.\install.ps1 -NotesDir D:\Notes       # choose the notes folder up front
.\install.ps1 -TidyModel qwen3.8:27b   # choose models (see "Models" below)
.\install.ps1 -Uninstall               # remove the profile block and logon shortcut
```

Choose models with `-CaptureModel`, `-TidyModel` and `-EmbeddingModel`. Other switches: `-SkipDependencies`, `-SkipModels`, `-SkipHotkeys`, `-SkipProfile`. Keep the program folder where it is after installing, because the profile and hotkeys point at it. If you move it, run the installer again.

Uninstalling leaves your notes, settings, Ollama and its models alone.

## Using it

### Start by copying something

Everything begins with the clipboard. Put the text you want to keep on it, then press **Win + ;**. For example:

| You are looking at... | How to get it onto the clipboard |
|---|---|
| A long Reddit thread, forum answer or blog post | Select the useful part (or **Ctrl + A** for the whole page) and press **Ctrl + C**. Usernames, ads and chatter get stripped out. |
| A documentation page or a chat with an AI assistant | Select the steps or the answer and **Ctrl + C**. |
| A command and its output in a terminal | Select it in Windows Terminal and **Ctrl + C**. |
| Code or a config file in your editor | Select it and **Ctrl + C**. The model is told to copy code exactly (fenced code blocks are checked, and if one was altered your original text is kept), but glance over anything critical. |
| Text you **cannot** select: an image, a screenshot, a video frame, a slide, an error dialog, a scanned PDF | Press **Win + Shift + T** and drag a box around it (see below). |

#### Grabbing text from images with Win + Shift + T

Windows 11 has a built-in **text extractor**, part of the Snipping Tool. Press **Win + Shift + T**, drag a rectangle around any text on screen, and the recognized text is copied to your clipboard. Then press **Win + ;** as usual. It is very handy for a command shown in a YouTube video, a settings screen in a screenshot, or an error message in a window that will not let you select its text.

- Glance over what it read before relying on it, especially commands and paths: text recognition can confuse similar characters (`0` and `O`, `l` and `1`).
- If **Win + Shift + T** does nothing, update the Snipping Tool from the Microsoft Store. Another route is **Win + Shift + S**, take a snip, and use *Text actions* in the Snipping Tool window. [PowerToys](https://learn.microsoft.com/windows/powertoys/) has its own *Text Extractor* too.

TidyNotes captures **text** only. If the clipboard holds just a picture (for example after a plain screenshot), you will get a "Nothing to capture" notice, so extract the text first.

### Hotkeys

| Keys | What happens |
|---|---|
| **Win + ;** | Distills the clipboard, adds it to your inbox, and asks what it is about (see [Choosing the topic](#choosing-the-topic)). |
| **Win + Z** | Files every inbox entry into a note. The toast shows what is new and what was updated. |

A silent "Capturing…" / "Tidying…" toast appears at once and is replaced by the result. Problems get their own toast: Ollama not running, a model not installed, or entries that failed and stayed in the inbox.

#### Choosing the topic

After **Win + ;** a small window shows the topic the AI suggests, ready to be typed over. Your text is already saved in the inbox at that point, so nothing is lost whatever you do here. The line under the field tells you whether the topic adds to an existing note or creates a new one.

| You do | What happens at the next tidy |
|---|---|
| Press **Enter** (keep the suggestion) | The entry goes into the note of that name, created if it does not exist |
| Type or pick another topic | The same, with your topic. The list offers your existing notes |
| **Let AI decide**, press **Esc**, or clear the box | Tidy chooses the note itself |

A topic you confirm or type is followed exactly: the model has no say in where the entry goes. This is the dependable way to file long material such as cheat sheets, where small models guess wrong most. If you would rather never be asked: `Set-TidyNotesConfig -Name AskTopic -Value off`. For scripts: `Invoke-TidyNotesCapture -Topic Docker`.

- **The topic is the note's name.** Use the same one (`Docker`) for related captures and they collect in one note. Characters a file name cannot hold are removed.
- **No suggestion?** If Ollama could not be reached, the text is saved as raw and the field starts empty. You can still type a topic.
- **Answer before you tidy.** If you press **Win + Z** while a window is still open, that entry is filed without your topic and a warning tells you.

#### Why two hotkeys?

Capturing and filing are different jobs, so they are separate on purpose:

- **Win + ;** is for the moment you find something worth keeping. It has to be quick, so it uses a **small, fast-loading model** just to boil the text down, drop it in `inbox.md` and suggest a topic; one press of **Enter** and you are back to what you were doing. Press it as often as you like: every press adds another entry and nothing caps the number waiting (in testing, 20 presses at the same instant all landed intact). It is also safe to keep capturing while a tidy is running: those entries simply wait for the next one.
- **Win + Z** is for when you have a minute to spare. A model reads everything waiting in the inbox and decides where each piece belongs: an existing note, or a new one. It only runs when you ask, so it never gets in your way, and because nobody is waiting on it, it is the place to use a **bigger model** if you have one. You do not need one: in testing, several 4B models filed 96 to 100% of the samples correctly (see [Models](#models)).

Each stage has its own model setting (`CaptureModel` and `TidyModel`), and `Test-TidyNotesModel` (see [Models](#models)) measures which model suits which job on your hardware. Using the same model for both is perfectly fine.

> **Memory note.** Using two different models works smoothly when **both fit in your GPU memory at the same time**. Ollama keeps them loaded together, so capturing stays fast even while a tidy is running (on a 32 GB GPU, capture with a 3 GB model took under a second while a 17 GB model was tidying). If the two models together are bigger than your GPU memory, Ollama has to unload one to load the other: nothing is lost, but a capture can stall for several seconds while a tidy is running. On a small GPU or a laptop, either choose two small models whose combined size fits, or use the **same model for both**, which keeps just one loaded. `ollama ps` shows what is loaded and how much memory it uses.

### Finding your notes

In **PowerShell 7** (see [Open the right PowerShell](#open-the-right-powershell)):

```powershell
notes                    # list notes, newest first, with tags
notes git                # show a note (case-insensitive; an unambiguous prefix works)
notes ollama pull        # search every note for a phrase, with highlighting
notes -Tag ai            # notes with a tag
notes 'a.*b' -Regex      # regular-expression search
editnote git             # open a note in your editor
editnote git -s undo     # edit just one section (see below)
notes -s undo a commit   # search by meaning (see below)
notes -r 1               # read the full section of search result 1
```

Tab completion works for note names, and for section names with `editnote -s`. Searches are literal and case-insensitive, so apostrophes and symbols are safe.

### Search by meaning

Word search only finds the words you type. **Semantic search** finds notes by what they are about, so you can ask a question in your own words:

```powershell
notes -s how do I take back my last commit     # finds your "git reset" section even if it never says "take back"
notes -s turn off every linux environment -Top 10
```

`-s` is short for `-Semantic`. It needs the small `nomic-embed-text` embedding model (about 274 MB), which the installer pulls for you. If you skipped that step (`-SkipModels`) or set things up by hand, run `ollama pull nomic-embed-text` once.

Each result shows a score (higher is closer in meaning), the note and section it came from, and the line it starts on. Only the best section of each note is shown; `-Top` sets how many notes (6 by default).

- Every section of every note is turned into a vector by the embedding model and kept in an index next to your settings file, **never in your notes folder**, so it is never committed.
- The index keeps itself current: before a search it re-embeds only the notes that changed (a quick check), and once you have used semantic search, every tidy refreshes it at the end, so the next search has nothing to wait for. Notes you copy into the folder by hand are picked up by the next search. There is nothing to rebuild; `Update-TidyNotesIndex -Force` does it anyway if you ever want to.
- Scores depend on the embedding model, so compare them within one search rather than against a fixed number.
- The model is the `EmbeddingModel` setting. `embeddinggemma` (622 MB) is a larger alternative; after changing it, the index is rebuilt automatically.

### Reading a whole section

A search result shows only the first line or so of what it found. The results are numbered, so you can read the whole thing without opening the file and hunting for the line:

```text
> notes -s how to set keyboard to not use num keys in blender

[1]  0.79  Blender › Keyboard  (line 25094)
      Emulate Numpad : The Numpad keys are used quite often in Blender and are not assigned ...
[2]  0.62  Code Harness › 6.6 Add-on updated and smooth-shading rule added  (line 223)
      ...

Read a section: notes -r 1    Open it in your editor: notes -e 1
```

| Command | What it does |
|---|---|
| `notes -r 1` | Shows the whole section of result 1, rendered with glow (`-r` is short for `-Read`) |
| `notes -e 1` | Opens that note in your editor at the section (`-e` is short for `-Edit`) |
| `notes -s <question> -r 1` | Searches and reads the top result in one step |

- **What counts as a section:** everything from the result's heading to the next heading of the same or a higher level, so its subsections come with it.
- **Very large notes:** if a result is the title of a note whose title section runs past 200 lines, only the introduction is shown. Use `-e` to see the rest.
- **Long sections** scroll past; scroll back in your terminal, or use `-e`.
- **Which search the numbers refer to:** the last search by meaning in the same terminal. Word search (`notes git`) results are not numbered. If the note has changed since the search, the heading is found again; if it is gone, you are asked to search again.
- **Opening at the line** works with Neovim, Vim, nano, micro, Microsoft Edit (`edit`), VS Code, Cursor and Notepad++ (set yours with `Set-TidyNotesConfig -Name Editor -Value <program>`). Other editors, such as Notepad, open the file and tell you the line number.

For scripts, `Show-TidyNotesSection` does the same, and accepts a piped result:

```powershell
Search-TidyNotesNote -s 'undo a commit' | Select-Object -First 1 | Show-TidyNotesSection
```

### Editing one section

To add, fix or remove something in one section without scrolling through the whole note:

```powershell
editnote git -s 'Undo a commit'
editnote git -s undo              # the start of a name is enough
editnote git -s <Tab>             # cycle through the note's sections (Ctrl + Space shows a menu)
```

> In `editnote`, `-s` is short for `-Section`. In `notes`, `-s` means search by meaning (`-Semantic`).

1. The section, including its subsections, opens in a temporary draft in your editor.
2. Make your changes, then **save and close** the draft.
3. Press **Enter** in the terminal. The draft replaces the section, and the rest of the note is left alone.

This works in any editor, including Notepad.

| You | What happens |
|---|---|
| Name a section that does not exist | The draft starts with that `##` heading. The section is added at the end of the note only if you write something under it. |
| Type a name that matches several sections | They are listed and you pick one by number. |
| Change nothing | You are asked once more, in case you had not saved. Press Enter again to cancel. |
| Empty the draft | You are asked before the section is deleted. |
| Remove the heading line | You are warned that the text would join the section above, and asked whether to save. |

- **Which headings:** `##` and deeper. To change the title or the text above the first section, open the whole note with `editnote git`.
- **Check the name:** a mistyped name starts a new section. The terminal says so before the draft opens.
- **Changes made meanwhile:** if tidy adds to the note while you are editing, its addition is kept. If the section you are editing changed, nothing is overwritten.
- **Your draft is not lost:** when it cannot be saved, or you decline to save it, the terminal shows where the draft file is.
- **Tab completion:** **Tab** cycles through section names, and **Ctrl + Space** shows them all as a menu. Both also match text inside a name (type `-s commit` first). Type the note name before `-s`.

### What a note looks like

```markdown
---
tags: [ai, ollama]
---
# Ollama

> Running local language models with Ollama.

---

## Pulling a model

Run `ollama pull gemma3:4b` from Windows PowerShell, then `ollama list` to verify.

---

## Fixing "model not found"
...
```

One title per note, written once when the note is created. New captures are appended as `##` sections and **never rewrite or retitle** what is already there. The tags in the frontmatter are hidden when you view a note with glow (GitHub shows them as a small table). Hand-written notes never get a title or tags added to them; tidy only appends new sections.

## How filing decides

An entry with a topic (see [Choosing the topic](#choosing-the-topic)) goes to the note of that name, and nothing below applies. For every other entry the model proposes a note from your existing ones, and plain checks confirm it, because small models are not always reliable:

- the model's choice is accepted if the note is actually **mentioned** in the snippet (its name or a tag), or if the model rates the fit as clear **and** the snippet shares vocabulary with the note's description;
- the model's own words are read too: small models often name the note they mean without choosing it (a suggested name like "PowerShell execution policy"), so a suggested name that contains an existing note's name as a whole word is filed into that note, as is a tag that names a note when the snippet also fits its description. This is what stops near-duplicates such as "Ollama Models" next to "Ollama";
- for long text, a word shared with a note's description is not counted as evidence, and if the suggested name is plainly what the text is about (it appears repeatedly) while the picked note is never named, it becomes a new note;
- anything else becomes a **new note** rather than polluting an existing one;
- a new note's one-line description is written from that first entry alone, in a separate request, so nothing from your other notes can leak into it;
- note names are sanitized, matched case-insensitively against what exists, and filing the same content twice is detected and skipped;
- tags do not spread onto existing notes unless they are already in use.

If filing looks wrong, `notes` and `editnote` are your tools. Fixing it by hand is a normal part of using it, and `editnote <note> -s <section>` opens just the part to fix.

## Models

The model is a setting, with a separate choice for each stage (`CaptureModel` and `TidyModel`). **A small model is enough.** The default `gemma3:4b` does both jobs well, and a bigger one is an optional extra.

Measured with `Test-TidyNotesModel` on one machine (an RTX 5090, thinking off, a single run, 5 capture samples and 24 filing samples, so differences of a few points are noise; two long cheat sheets have been added to the benchmark since):

| Model | Size | Capture | Tidy | Speed per call |
|---|---|---|---|---|
| `gemma3:4b` (default) | 3.1 GB | 97% | 96% | 0.4 s |
| `qwen3.5:4b` | 3.1 GB | 82% | 100% | 0.4 to 0.5 s |
| `gemma4:e4b` | 6.1 GB | 97% | 100% | 0.3 s |
| `gemma4:12b-it-q4_K_M` | 7.5 GB | 100% | 96% | 0.4 to 0.6 s |
| `qwen3.8:27b` | 16.5 GB | 100% | 100% | 0.7 to 0.9 s |

Speeds will differ on your hardware (a laptop CPU is slower), so measure your own with the command below. On a large GPU, a bigger model for **tidy** is the safest choice, because tidy runs on demand and speed hardly matters there:

```powershell
ollama pull qwen3.8:27b
Set-TidyNotesConfig -Name TidyModel -Value qwen3.8:27b
```

### Choosing a model with data

`Test-TidyNotesModel` runs the same samples through any models you name and tells you which is fastest while still good enough. Your settings are not changed.

```powershell
Test-TidyNotesModel                                       # the models in your config
Test-TidyNotesModel -Model gemma3:4b, qwen3.8:27b         # compare (Tab completes installed models)
Test-TidyNotesModel -Model gemma3:4b -Quick               # a fast check (its recommendation is marked provisional)
Test-TidyNotesModel -Model qwen3.8:27b -Thinking Auto, Off   # does thinking help, or only cost time?
```

- **Capture** is scored on messy samples (a Reddit thread, a script with chatter, a JSON config, a short tip, a long thread): the commands and facts must survive, the usernames and chatter must go, and the result must be well formed.
- **Tidy** is scored on whether the real filing logic puts 26 snippets (including long cheat sheets) in the right note. A wrong answer is either a **Duplicate** (a new note although one existed) or **Misfiled** (the wrong note).
- The report shows score, time per call, load time and size, then recommends the **fastest model that reaches the quality bar** (90% for capture, 95% for tidy, since a wrong filing costs more than a second of waiting). Use `-PassThru` to get the results as objects, including exactly which checks failed.
- **Thinking models** (for example qwen3 and gemma4) reason before they answer, which can make each call several times slower. `-Thinking Auto, Off` tests both ways so you can see whether the reasoning is worth the time, and the `CaptureThinking` / `TidyThinking` settings turn it off for a stage.

**Read the numbers with some suspicion.** Borderline samples can flip between sessions even at temperature 0, and each sample moves the score by a few points, so treat differences of a few points as noise and compare models in the *same* run. A recommendation based on only a handful of samples (including any `-Quick` run) is labelled **provisional**. Repeating the same samples with `-Repeat` mostly steadies the timings, because a model tends to give the same answer to the same question within a session.

## Settings

Stored in `%APPDATA%\TidyNotes\config.json`; change them with `Set-TidyNotesConfig -Name <setting> -Value <value>` (Tab completes the names). `Get-TidyNotesConfig` shows what is in effect.

| Setting | Default | Meaning |
|---|---|---|
| `NotesDir` | `Documents\Notes` | Where your notes and the inbox live. `TIDYNOTES_DIR` overrides it. |
| `CaptureModel` | `gemma3:4b` | Model for distilling a capture |
| `TidyModel` | `gemma3:4b` | Model for choosing where things go |
| `OllamaUrl` | `http://localhost:11434` | Where Ollama listens |
| `NumCtx` | `8192` | Context window in tokens. Raise it for very long captures. |
| `CaptureThinking` | `off` | `off` switches thinking off for models that think: much faster, and safe, because a small thinking model can overthink until it runs out of room and return nothing. `auto` lets the model think. |
| `TidyThinking` | `off` | The same for tidy. Thinking can help a little on large models, so measure with `Test-TidyNotesModel -Thinking Auto, Off` before turning it on. |
| `EmbeddingModel` | `nomic-embed-text` | Model for search by meaning (`notes -s`, short for `-Semantic`) |
| `AskTopic` | `on` | `on` shows the topic window after **Win + ;**, `off` never asks |
| `Editor` | `nvim` | Used by `editnote` (falls back to `$env:EDITOR`, then notepad, then Microsoft's terminal editor `edit`) |

## Your notes and git

Your notes are just a folder, so you can put them under git for history and an off-machine backup. The installer adds a `.gitignore` (so raw clipboard captures in `inbox.md` and the `.backup\` folder are never committed) and a `.gitattributes` to the notes folder if they do not exist. **TidyNotes never runs git for you.** Review what changed and commit and push deliberately:

```powershell
cd <your notes folder>
git init
git status
git diff
git add <files>
git commit -m "..."
```

Keep a notes repository **private**: notes can contain things you would not want public.

## Troubleshooting

| Symptom | What to do |
|---|---|
| Toast says "Ollama isn't running" | Start the Ollama app. Your text was saved as raw and is distilled at the next tidy. |
| "Model not installed" | Run the `ollama pull ...` command shown in the toast. |
| `notes -s` says the model is not installed | Run `ollama pull nomic-embed-text` (the installer normally does this). |
| `notes -s` results look out of date | Run `Update-TidyNotesIndex -Force` to rebuild the search index. |
| Toast says "The model gave no usable answer" | A thinking model ran out of room reasoning. Thinking is off by default; if you turned it on, set it back with `Set-TidyNotesConfig -Name TidyThinking -Value off` (or `CaptureThinking`). |
| The topic window opens behind other windows, or you cannot type in it straight away | Reload the hotkey script (right-click the AutoHotkey tray icon, **Reload Script**), which is needed once after updating TidyNotes. Clicking **TidyNotes - Topic** on the taskbar also brings it forward. |
| Toast says "Captured, without a topic" | Your text is safely in the inbox (or was already filed); only the topic was not recorded. The toast gives the reason. |
| `notes` is "not recognized as the name of a cmdlet" | You are probably in Windows PowerShell 5.1. Type `pwsh`, or open **PowerShell 7** from the Start menu. Already in PowerShell 7? Open a new window, and if it persists run `.\install.ps1` again. |
| PowerShell 7 shows "TidyNotes.psm1 is not digitally signed" | The files are still marked as downloaded (ZIP download). Run `.\install.ps1` again and agree to unblock, or `Get-ChildItem <program folder> -Recurse \| Unblock-File`, then open a new window. |
| `editnote` says "No editor found" | Install one (`winget install Microsoft.Edit`, or `Neovim.Neovim`), or point TidyNotes at one you have: `Set-TidyNotesConfig -Name Editor -Value <program>`. |
| Nothing happens on the hotkey | Check that the AutoHotkey icon is in the tray. Run `.\install.ps1` to start it and recreate the logon shortcut. |
| No toasts | `Install-Module BurntToast -Scope CurrentUser`, or run the installer. |
| A note went to the wrong place | Move the section by hand with `editnote`. Tidy only appends, so nothing else is affected. |
| An entry keeps failing in tidy | It stays in `inbox.md` (look for the `<!-- tn:begin ... -->` marker). The failure reason is in the tidy toast, and `Invoke-TidyNotesTidy -Verbose` shows the model's decisions. |

To see what a tidy would do without changing anything, run `Invoke-TidyNotesTidy -WhatIf`. Before tidy changes the inbox it saves a copy to `<notes>\.backup\inbox-<time>.md` (the last 10 are kept).

## Repository layout

```
install.ps1           installer (works from Windows PowerShell 5.1 or 7)
hotkeys\              TidyNotes.ahk and the two scripts it runs
src\TidyNotes\        the PowerShell module
  Public\             commands: notes, editnote, Invoke-TidyNotesCapture, Invoke-TidyNotesTidy, ...
  Private\            internals: Ollama client, inbox, topic window, filing, embeddings and search, toasts, installer helpers
assets\               toast icon and the README diagram (editable in draw.io)
tests\                Pester tests
.github\workflows\    runs the tests on GitHub
LICENSE               the MIT License
```

### Development

```powershell
Install-Module Pester -MinimumVersion 5.5 -Force -SkipPublisherCheck -Scope CurrentUser   # Windows ships an old Pester
Invoke-Pester .\tests -Output Detailed
```

The tests need no Ollama: it is mocked. Tests marked "live" run against a real local Ollama with `gemma3:4b` (and `nomic-embed-text` for search by meaning) when available, and skip themselves otherwise. GitHub Actions runs the suite on every push and pull request.

Useful for debugging:

```powershell
Import-Module .\src\TidyNotes\TidyNotes.psd1
Test-TidyNotesOllama                   # is Ollama up, are the models installed?
Update-TidyNotesIndex -Force           # rebuild the search-by-meaning index
Invoke-TidyNotesCapture -Text 'some text'
Invoke-TidyNotesTidy -WhatIf -Verbose  # preview filing, and see the model's decisions
```

## Third-party software and models

TidyNotes does not include or redistribute the software or models below. They are downloaded from their publishers, and your use of them is subject to their licences. When the installer uses winget, it accepts the package and source agreements on your behalf (`--accept-package-agreements --accept-source-agreements`). Use `.\install.ps1 -SkipDependencies` if you would rather install the programs yourself.

| Component | Used for | Licence |
|---|---|---|
| [Ollama](https://github.com/ollama/ollama) | Runs the models | MIT |
| [AutoHotkey v2](https://github.com/AutoHotkey/AutoHotkey) | Hotkeys | GPL-2.0 |
| [PowerShell 7](https://github.com/PowerShell/PowerShell) | Runs TidyNotes | MIT |
| [glow](https://github.com/charmbracelet/glow) | Displays notes | MIT |
| [BurntToast](https://github.com/Windos/BurntToast) | Notifications | MIT |
| [Neovim](https://github.com/neovim/neovim) (optional) | Editor | Apache-2.0 and Vim |
| `gemma3:4b` | Default model for capture and tidy | [Gemma Terms of Use](https://ai.google.dev/gemma/terms), including its [Prohibited Use Policy](https://ai.google.dev/gemma/prohibited_use_policy) |
| `nomic-embed-text` | Search by meaning | Apache-2.0 |

The Gemma terms are Google's own and are not an open-source licence. Read them before using the default model; if you prefer another, set `CaptureModel` and `TidyModel` (see [Models](#models)). Every model has its own terms, which you can read with `ollama show <model> --license`.

AI models make mistakes. Check commands and facts in your notes before relying on them.

## License

TidyNotes is released under the [MIT License](LICENSE). Copyright (c) 2026 Total Edge Tech. The licence covers TidyNotes itself, not the third-party software and models above.
