# Windows Burp loader (KeygenForm + javaagent)

## Layout

```
loader/
├── src/com/burp/loader/   # source
├── dist/                  # build output (gitignored)
│   ├── classes/
│   └── burploader.jar
├── META-INF/MANIFEST.MF
├── build.sh
└── .burp.config.ini       # local keygen prefs (optional)
```

## Build

Needs **JDK 17–21** with `jdk.internal.org.objectweb.asm` (OpenJDK). JDK 25+ removed the internal ASM packages — build fails there.

- **WSL (build):** `sudo apt update && sudo apt install -y openjdk-21-jdk`
- **Windows (run Burp):** [Temurin 21](https://adoptium.net/temurin/releases?version=21&os=any&arch=any)

```bash
./build.sh
```

Produces `dist/burploader.jar`.

## Run

Preferred (what `burpsuite.bat` does): KeygenForm reads `.burp.config.ini` next to the jar.

```bash
java -jar dist/burploader.jar
```

`.burp.config.ini` defaults written by `burp/main.sh`:

| Key | Default | Meaning |
|-----|---------|---------|
| `auto_run` | `0` | Do not auto-launch Burp when KeygenForm opens |
| `ignore` | `0` | Do not skip the keygen UI |

Manual agent launch (advanced; also needs ASM exports on the JVM that launches Burp):

```bash
java --add-exports java.base/jdk.internal.org.objectweb.asm=ALL-UNNAMED \
     --add-exports java.base/jdk.internal.org.objectweb.asm.tree=ALL-UNNAMED \
     -javaagent:dist/burploader.jar -jar burpsuite_pro.jar
```

Educational / authorized use only.
