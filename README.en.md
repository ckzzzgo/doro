<div align="center">
<img src="./docs/media/head.png">
<h1 style="text-align: center; margin-top: -10px;">Dororo</h1>
<p style="text-align: center;">I'm Doro, the little dog who lives on your desktop.</p>
</div>

<div align="center">

**English** · [中文](./README.md)

</div>

> A continuation of [MelanTech/Dororo](https://github.com/MelanTech/Dororo), built on top of the original. Made with Godot 4.4.1 Mono. Windows only for now.
>
> Heads up: my settings window is still Chinese-only. Wherever you need to click something, this page gives you the Chinese label followed by what it means.

# 🐾 Who I Am

Hey. Human. I'm Doro. Pink hair, purple bow, big head, stubby little paws.

I live on your desktop. I'll hang around while you work. Talk to me when you're bored, scratch my head whenever you feel like it — and the moment you start typing, I'll flop onto my own little desk and clatter away at my own keyboard, right there beside you.

<div align="center">
<img src="./docs/media/idle.gif">
</div>

# ✨ Things I Do

- **Wander your desktop** — I take myself for walks. No supervision required
- **Watch your cursor** — wherever it goes, my eyes follow
- **Get petted** — head scratches make me happy. Anywhere else… *hmph*
- **Cling to the edge** — drag me to the side of your screen and I'll settle in, peeking out at you
- **Talk with you** — hook me up to an LLM and I can hold a conversation. DeepSeek out of the box
- **Type along** — when you start typing, I climb onto a little desk and type too
- **Show up on my own** — switch on autostart and I'll be waiting when you boot
- **Get out of the way** — go fullscreen for a movie or a game and I'll hide myself
- **Grow and shrink** — scroll to resize me
- **Stay off your taskbar** — I won't clutter it up while you're working

# 🖱️ How to Play With Me

<div align="center">
<img src="./docs/media/move.gif" width="320">
<p>Left-click and drag: take me with you</p>
</div>

<div align="center">
<img src="./docs/media/resize.gif" width="320">
<p>Scroll wheel: make me bigger / smaller</p>
</div>

<div align="center">
<img src="./docs/media/stroll.gif" width="320">
<p>Right-click and hold: pet me</p>
</div>

<div align="center">
<img src="./docs/media/toolbar.gif" width="320">
<p>Middle-click: open the menu</p>
</div>

<div align="center">
<img src="./docs/media/dock.gif" width="320">
<p>Drag me to the edge of the screen: I'll stay put there</p>
</div>

# 🍊 How to Talk to Me

Human. If you want to talk to me, you have to bring me oranges first.

1. Sign up at the [DeepSeek open platform](https://platform.deepseek.com/) and get yourself an API key
2. Middle-click to open the menu → **设置** (Settings) → scroll down to **聊天设置** (Chat)
3. Fill it in like this:

| Field | What goes in it |
|---|---|
| API地址 (API URL) | `https://api.deepseek.com` |
| API Key | that string you just got |
| 模型名称 (Model name) | `deepseek-v4-flash` |

<div align="center">
<img src="./docs/media/chat_settings.png" width="420">
<p>Roughly what it should look like when you're done (my personality is blurred out here — you'll be able to see yours)</p>
</div>

Not sure which models you can choose from? Click **连接并获取模型** (Connect and fetch models). If it connects, you filled everything in right, and it'll list what's available.

Close the settings, middle-click → **聊天** (Chat), and we can talk.

That **Prompt设置** (Prompt) box further down holds my personality. If you want me to be someone else, human, that's the place to change it.

**Other providers work too:** anything OpenAI-compatible will do — run models locally with **Ollama** or **LM Studio**, or point me at **OpenAI**, **Anthropic** or **OpenRouter**. Just swap the API URL for theirs.

# 📥 Take Me Home

Grab the latest build from [Releases](https://github.com/ckzzzgo/doro/releases/latest).

Unzip it anywhere you like and double-click `dororo.exe`. There's nothing else to install.

To upgrade, quit me first (right-click my tray icon → **退出** / Quit), then unzip the new version over the old one. My settings don't live in my folder, so you won't lose yours.

# ⚠️ Licensing

Dororo is an unofficial, noncommercial fan-made desktop pet inspired by SHIFT UP's *GODDESS OF VICTORY: NIKKE*. Rights to the original work belong to SHIFT UP and the respective rights holders. This project is not affiliated with, sponsored by or endorsed by SHIFT UP. See [SHIFT UP's fan creation guidelines](https://policy.shiftup.co.kr/ip/zh-tw/index.html).

The code derives from [MelanTech/Dororo](https://github.com/MelanTech/Dororo) and is licensed under [GPL-3.0](./LICENSE). The model creator separately authorized this project to use and adapt the model. See [NOTICE](./NOTICE) for the terms covering the character, model and third-party components.

# ❤️ Thank You

I only get to show up on your desktop because of these people:

- [MelanTech/Dororo](https://github.com/MelanTech/Dororo) —— the project that made me in the first place
- [0x4682B4](https://afdian.com/a/0x4682B4) —— made my [Live2D model](https://afdian.com/p/181458b4353211efa9f352540025c377), which is what lets me move. Please mind the terms set by the model's author and by the rights holders of the original character
- [ibitsu_paint](https://x.com/ibitsu_paint) drew the [Doro cursor](https://x.com/ibitsu_paint/status/1788513498827518292) used as the basis for the tray icon in earlier versions.
- [MizunagiKB](https://github.com/MizunagiKB) —— made the [Godot Live2D](https://github.com/MizunagiKB/gd_cubism/) plugin
- [HotariTobu](https://github.com/HotariTobu) —— made the [gd-data-binding](https://github.com/HotariTobu/gd-data-binding) plugin
