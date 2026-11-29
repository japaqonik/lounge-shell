# Lounge Shell – specyfikacja techniczna

**Lounge Shell** to własny, prosty shell na telewizor 4K oparty na Quickshell i Raspberry Pi 5. Obsługa wyłącznie z pilota (airmouse USB): strzałki, Enter, Back, Home. Nazwa (angielskie *lounge*, czyli salon i miejsce wypoczynku, plus *shell*) bierze się stąd, że wszystko ma być wygodne z kanapy. W identyfikatorach technicznych (usługa, skrypty, katalogi konfiguracji) używane jest krótkie `lounge`, a repozytorium nazywa się `lounge-shell`.

Dokument dla agenta implementującego. Zawiera opis i wymagania, bez gotowych skryptów: skrypty pipeline'u i pliki konfiguracyjne agent pisze na podstawie sekcji 3, 5 i 11.

> Zasada pracy: nie zgaduj API. Wszystko, co dotyczy Quickshella (typy QML, właściwości, sygnały, opcje CMake), weryfikuj w dokumentacji i źródłach projektu (quickshell.org, repozytorium). Miejsca oznaczone **[WERYFIKUJ]** to założenia do sprawdzenia.

---

## 1. Cel i zakres

### Funkcje (MVP)
1. **Menu główne**: dwa duże kafle aplikacji (Przeglądarka, Pliki) oraz małe okrągłe ikony w rogu (Ustawienia, Wyłącz).
2. **File manager**: lista katalogu w stylu konsolowym, sterowana strzałkami.
3. **Odtwarzanie**: wybór pliku wideo odpala VLC na pełnym ekranie.
4. **Przeglądarka** w trybie kiosk.
5. **Jedna aplikacja naraz**: przeglądarka albo VLC, nigdy obie i nigdy dwie instancje.
6. **Przycisk Home** zamyka aplikację i wraca do ekranu głównego. **Back** zostaje dla aplikacji (w przeglądarce wstecz) i dla nawigacji w launcherze.
7. **Ekran ustawień**: ekran (tryb, skala), katalog startowy, adres startowy przeglądarki, motyw.
8. **Konfiguracja** wyglądu i listy aplikacji bez zmian w kodzie (sekcja 9).
9. **Powrót do launchera** z zachowaniem stanu (katalog i zaznaczenie).

### Poza zakresem
- Biblioteka mediów, okładki, metadane, playlisty, napisy.
- Wielu użytkowników, sterowanie z telefonu.
- Pilot IR i HDMI-CEC (sterowanie wyłącznie przez airmouse USB: klawiatura i mysz).

---

## 2. Środowisko

| Element | Wartość |
|---|---|
| Sprzęt docelowy | Raspberry Pi 5, telewizor 4K przez HDMI |
| System na Pi | Raspberry Pi OS Lite, **preferowany Trixie** (nowsze Qt6). Bookworm może mieć za stare Qt **[WERYFIKUJ minimalną wersję Qt w README Quickshella]** |
| Kompozytor | **labwc** (Wayland) |
| Shell | **Quickshell** zbudowany ze źródeł na Pi |
| Odtwarzacz | VLC |
| Przeglądarka | Chromium (domyślna w Pi OS) albo Firefox |
| Wejście | Airmouse USB: klawisze (strzałki, Enter, Esc/Back, Home) i mysz |
| Maszyna deweloperska | Laptop lub stacjonarka (Linux, macOS lub WSL). **Quickshell nie jest tu potrzebny.** Potrzebne: `ssh`, `rsync`, `make`, `inotify-tools` (tryb watch) |

**Testowanie odbywa się wyłącznie na Pi przez SSH.** Kod edytowany na maszynie deweloperskiej jest synchronizowany na Pi, a Quickshell przeładowuje się sam (sekcja 11).

### Dlaczego labwc, a nie Cage
- labwc wspiera `wlr-output-management`, więc skalę wyjścia ustawia się jednym poleceniem (`wlr-randr`) i dotyczy wszystkich aplikacji (kluczowe dla 4K).
- Cage jest prostszy, ale nie ma sensownego skalowania wyjścia.
- Launcher robimy jako zwykłe okno (`FloatingWindow`), nie `PanelWindow`, żeby nie zależeć od layer-shell. **[WERYFIKUJ dostępność `FloatingWindow` w zbudowanej wersji Quickshella]**

---

## 3. Architektura

```
tty1 (autologin) ──► labwc
                      ├─ autostart: lounge-apply-display (skala i tryb z settings.json)
                      ├─ autostart: systemctl --user restart lounge.service
                      ├─ skróty: Home → quickshell -c lounge ipc call app home
                      └─ okna aplikacji (VLC, przeglądarka) – maksymalizowane
lounge.service (systemd --user) ──► quickshell -c lounge   (launcher)
                                     └─ lounge-run <id> <komenda>   (aplikacja)
```

Launcher jest jednym pełnoekranowym oknem. Aplikacje uruchamiane są przez wrapper `lounge-run` i pojawiają się nad nim. Po zakończeniu procesu launcher wraca do poprzedniego widoku.

### Struktura repozytorium

```
lounge-shell/
├── Makefile                    # komendy deweloperskie (sekcja 11)
├── .gitignore                  # m.in. deploy/pi.env
├── shell/                      # QML, trafia do ~/.config/quickshell/lounge na Pi
│   ├── shell.qml               # punkt wejścia, okno, przełączanie widoków
│   ├── AppRunner.qml           # singleton: procesy, blokada, IPC (home, status, launch)
│   ├── Settings.qml            # singleton: odczyt i zapis settings.json
│   ├── Theme.qml               # singleton: kolory, czcionki, rozmiary
│   ├── config.js               # domyślna konfiguracja (aplikacje, katalogi, klawisze)
│   ├── MainMenu.qml            # kafle i ikony w rogu
│   ├── PowerDialog.qml         # potwierdzenie wyłączenia lub restartu
│   ├── SettingsView.qml        # ekran ustawień
│   ├── FileBrowser.qml         # lista plików i katalogów
│   ├── assets/icons/*.svg      # ikony (własne SVG)
│   └── qmldir                  # rejestracja singletonów
└── deploy/                     # pipeline deweloperski (sekcja 11)
    ├── pi.env.example          # adres Pi, użytkownik (kopiowany do pi.env)
    ├── scripts/                # skrypty uruchamiane z maszyny deweloperskiej
    └── pi/                     # pliki wdrażane na Pi
        ├── labwc/              # autostart, rc.xml
        ├── systemd/            # lounge.service
        ├── bin/                # lounge-run, lounge-stop, lounge-status, lounge-apply-display
        └── profile/            # fragment .bash_profile (start labwc z tty1)
```

---

## 4. Sterowanie (wejście)

Wszystko musi działać samymi klawiszami; mysz jest dodatkiem.

| Akcja | Klawisze |
|---|---|
| Nawigacja | `Up`, `Down`, `Left`, `Right` |
| Zatwierdź | `Return`, `Enter` (keypad), opcjonalnie `Space` |
| Wstecz | `Escape`, `Backspace`, `Qt.Key_Back` (XF86Back) |
| Strona w górę i w dół | `PageUp`, `PageDown` |
| **Home** | `XF86HomePage` (kod do potwierdzenia na prawdziwym pilocie), awaryjnie `Alt+Home` |

Zasady:
- **Home jest globalnym skrótem w labwc**, bo gdy działa VLC lub przeglądarka, to one mają fokus i launcher nie widzi klawiszy. Skrót wywołuje IPC Quickshella (sekcja 5). Klawisz Home nie dociera więc do launchera jako zwykły klawisz.
- **Back** w aplikacji należy do aplikacji. Chromium obsługuje klawisz Back jako wstecz w historii. W VLC Back nie jest mapowany.
- Mapowanie kodów klawiszy airmouse w jednym miejscu (`config.js`, sekcja `keys`). README opisuje, jak sprawdzić kody klawiszy na Pi (`libinput debug-events --show-keycodes`) i jak je przemapować (`keyd` albo udev hwdb).
- Obsługa klawiszy w jednym miejscu (`Keys.onPressed` w korzeniu), delegowana do aktywnego widoku.
- Mysz: `MouseArea` w kaflach i wierszach (hover ustawia zaznaczenie, klik działa jak Enter), kółko przewija listę.
- **Debounce po powrocie z aplikacji**: przez 300 ms (konfigurowalne) ignoruj `Return`, żeby długie wciśnięcie nie odpaliło niczego ponownie.
- Zaznaczenie zawsze wyraźnie widoczne (ramka w kolorze akcentu), bo użytkownik siedzi na kanapie.

---

## 5. Uruchamianie aplikacji, blokada jednej instancji, Home

### Wrapper `lounge-run` (na Pi, w `~/.local/bin`)

Prosty skrypt powłoki, przez który startuje każda aplikacja: `lounge-run <id> <komenda...>`. Wymagania:
- zakłada blokadę `flock -n` na pliku `$XDG_RUNTIME_DIR/lounge.lock`; przy zajętej blokadzie kończy się kodem 99, więc druga instancja jest niemożliwa nawet po restarcie launchera,
- uruchamia komendę w tle, zapisuje `"<pid wrappera> <pid aplikacji> <id>"` do `$XDG_RUNTIME_DIR/lounge.pid`,
- na SIGTERM przekazuje sygnał aplikacji i czeka na jej zakończenie (po sygnale `wait` wraca wcześniej, więc trzeba poczekać drugi raz),
- na końcu usuwa plik PID i zwraca kod wyjścia aplikacji.

Pomocnicze skrypty:
- `lounge-stop`: czyta plik PID, wysyła SIGTERM do wrappera, czeka do ok. 3 s, a potem SIGKILL do aplikacji. Brak pliku PID oznacza, że nic nie działa.
- `lounge-status`: wypisuje `idle` albo `running:<id>` (sprawdza, czy proces wrappera żyje, i sprząta po nieaktualnym pliku PID).

### Maszyna stanów

```
IDLE ──launch(app)──► RUNNING ──proces zakończony lub lounge-stop──► IDLE
  ▲                      │
  └── launch() w stanie RUNNING jest ignorowane (zwraca false)
```

Po starcie lub przeładowaniu launchera `AppRunner` wywołuje `lounge-status`. Jeśli aplikacja działa, przechodzi w stan RUNNING (adopcja) i co sekundę sprawdza stan, aż aplikacja się zakończy. Dzięki temu hot reload w trakcie działania VLC nie gubi stanu.

### AppRunner (singleton) – szkic

```qml
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string currentApp: ""          // pusty, gdy nic nie działa
    readonly property bool busy: currentApp !== ""
    signal finished(string app)
    signal goHome()                          // launcher ma pokazać ekran główny

    function launch(appId, argv) {
        if (busy) return false;
        currentApp = appId;
        proc.command = ["lounge-run", appId, ...argv];
        proc.running = true;
        return true;
    }

    function home() {
        if (busy) stopProc.running = true;   // lounge-stop
        else goHome();
    }

    Process {
        id: proc
        onExited: (code, status) => {        // [WERYFIKUJ sygnaturę sygnału exited]
            const app = root.currentApp;
            root.currentApp = "";
            root.finished(app);
        }
    }
    Process { id: stopProc; command: ["lounge-stop"] }

    IpcHandler {                             // [WERYFIKUJ API IpcHandler]
        target: "app"
        function home(): void { root.home(); }
        function status(): string { return root.busy ? "running:" + root.currentApp : "idle"; }
        function launch(appId: string, arg: string): bool { return root.launchById(appId, arg); }
    }
}
```

- `launchById(appId, arg)` buduje komendę z listy aplikacji w `config.js` (`arg` to np. ścieżka pliku). Dla `appId == "fake"` (tylko gdy `dev.fakeApps = true`) uruchamia `sleep <arg>`, co służy testom pipeline'u bez prawdziwych aplikacji.
- Komendy podawaj jako **tablicę argumentów**, nie string do powłoki (spacje i polskie znaki w nazwach plików).
- Przeglądarki potrafią przekazać okno istniejącemu procesowi i od razu się zakończyć. Dla Chromium użyj osobnego `--user-data-dir` (czysty profil), dla Firefoksa `--no-remote` z osobnym profilem. **[WERYFIKUJ, że proces żyje do zamknięcia okna]**

### Komendy aplikacji (domyślne, w `config.js`)

| Aplikacja | Komenda (argumenty za `lounge-run <id>`) |
|---|---|
| VLC | `vlc --fullscreen --play-and-exit --no-video-title-show <ścieżka>` |
| Przeglądarka | `chromium --kiosk --ozone-platform=wayland --user-data-dir=<profil> --no-first-run --disable-session-crashed-bubble <url>` |

Skalowanie UI przeglądarki pochodzi od kompozytora (sekcja 10), bez `--force-device-scale-factor`.

### Home: przepływ
1. Użytkownik wciska Home na pilocie.
2. labwc wykonuje `quickshell -c lounge ipc call app home`.
3. Jeśli aplikacja działa: `lounge-stop`, a po zakończeniu procesu launcher wraca do poprzedniego widoku (katalog i zaznaczenie zachowane).
4. Jeśli nic nie działa: launcher przechodzi do ekranu głównego z dowolnego widoku (file manager, ustawienia).
5. Awaryjnie, gdy launcher nie odpowiada: `Alt+Home` wykonuje `lounge-stop` bezpośrednio, a `Alt+F4` zamyka okno z fokusem.

---

## 6. File manager

### Źródło danych
`FolderListModel` z `Qt.labs.folderlistmodel` **[WERYFIKUJ, że działa pod Quickshellem]**. Jeśli nie, alternatywa: `Process` z `find` lub `ls` i parsowanie, albo mały skrypt zwracający JSON.

### Zachowanie
- Katalog startowy z ustawień (domyślnie `~/Videos`). Dodatkowo skróty do punktów montowania USB (`/media/<user>`, `/run/media/<user>`).
- Najpierw katalogi, potem pliki, sortowanie alfabetyczne bez rozróżniania wielkości liter.
- Tylko katalogi i pliki wideo (filtr rozszerzeń w `config.js`: `mkv, mp4, avi, mov, webm, m4v, ts, mpg, mpeg, wmv`). Pliki ukryte domyślnie ukryte.
- Pierwszy wiersz to `..` (w katalogu startowym wraca do menu).
- `Enter` na katalogu: wejście. Na pliku: `AppRunner.launch("vlc", [...])`.
- `Back`: katalog nadrzędny; w katalogu startowym: powrót do menu. `Home`: zawsze ekran główny.
- Pamięć pozycji: dla każdego odwiedzonego katalogu zapamiętaj zaznaczenie i przywróć je po powrocie z VLC.
- Pasek ścieżki na górze (breadcrumb), liczba elementów i podpowiedź klawiszy na dole.
- Długie nazwy: elide w środku, pełna nazwa zaznaczonego elementu w osobnej linii.
- Pusty katalog: komunikat „Brak plików wideo”.

### Układ
Monospace, jeden wiersz to jeden wpis, ikony tekstowe (`[D]` i `[V]`), wyraźne podświetlenie zaznaczenia.

---

## 7. Menu główne

### Układ

```
┌────────────────────────────────────────────┐
│                          20:45   (⚙)  (⏻)  │   ikony małe, okrągłe, w rogu
│                                            │
│        ┌────────────┐  ┌────────────┐      │
│        │Przeglądarka│  │   Pliki    │      │   kafle duże, tylko aplikacje
│        └────────────┘  └────────────┘      │
└────────────────────────────────────────────┘
```

- Duże kafle są **tylko dla aplikacji** (lista z `config.js`). Domyślnie: Przeglądarka, Pliki.
- Małe okrągłe ikony w prawym górnym rogu, obok zegara: **Ustawienia** i **Wyłącz**. Kolejność: zegar, ustawienia, wyłącz.

### Nawigacja z pilota
- Dwie strefy fokusu: `tiles` i `corner`. Strzałka w górę z kafli przechodzi do rzędu ikon (zapamiętana ostatnia ikona), strzałka w dół wraca do kafli.
- W rzędzie ikon działają strzałki lewo i prawo. Zaznaczona ikona dostaje tę samą ramkę akcentu co kafel.
- `Enter` aktywuje element. `Back` w menu głównym nic nie robi.

### PowerDialog
`Enter` na ikonie Wyłącz otwiera małe okno z trzema przyciskami: **Anuluj** (domyślnie zaznaczony), **Restart**, **Wyłącz**. Akcje: `systemctl reboot` i `systemctl poweroff` przez `Process`. **[WERYFIKUJ, czy działa bez sudo dla aktywnej sesji lokalnej na Pi OS; jeśli nie, potrzebna reguła polkit]**

Zegar w rogu: `SystemClock` z Quickshella (konfigurowalny: włączony lub wyłączony, format 24h).

---

## 8. Ekran ustawień

Prosta lista pozycji (te same zasady nawigacji co file manager). Zmiany są zapisywane do `~/.config/lounge/settings.json` i mają pierwszeństwo przed wartościami domyślnymi z `config.js`.

| Pozycja | Opcje | Uwagi |
|---|---|---|
| Ekran: tryb | lista z `wlr-randr` (np. 3840x2160@30, 3840x2160@60, 1920x1080@60) | zastosowanie z potwierdzeniem, patrz niżej |
| Ekran: skala | 1, 1.5, 2 | jak wyżej |
| Katalog startowy | wybór katalogu w trybie przeglądania | po wyborze zapis ścieżki |
| Adres startowy przeglądarki | wybór z listy zdefiniowanej w `config.js` | klawiatura ekranowa jest poza MVP; dowolny adres przez edycję pliku lub SSH |
| Motyw | kolor akcentu (kilka gotowych), rozmiar czcionki (mały, średni, duży) | zmiana na żywo |
| O systemie | wersja launchera, wersja Quickshella, nazwa hosta, adres IP | tylko odczyt |

**Zmiana trybu lub skali ekranu**: po zastosowaniu (`lounge-apply-display`) pojawia się okno „Zachować to ustawienie?” z odliczaniem 15 s. Brak potwierdzenia lub brak obrazu przywraca poprzednie ustawienie. To zabezpiecza przed czarnym ekranem po wyborze trybu nieobsługiwanego przez telewizor.

Zapis `settings.json`: `FileView` z Quickshella **[WERYFIKUJ API zapisu]**, w razie problemów `Process` z `tee`.

`lounge-apply-display` to krótki skrypt powłoki: czyta `settings.json` przez `jq` (domyślnie 3840x2160@30Hz, skala 2), wybiera pierwsze wyjście z `wlr-randr` i ustawia tryb oraz skalę. Wywoływany z autostartu labwc i z ekranu ustawień. **[WERYFIKUJ format trybu w `wlr-randr`: `@30Hz` czy `@30`]**

---

## 9. Konfiguracja i motyw

### Warstwy konfiguracji
1. `shell/config.js`: domyślne wartości, wdrażane razem z kodem.
2. `~/.config/lounge/settings.json`: ustawienia użytkownika z ekranu ustawień, **nie nadpisywane przez deploy**.

### `config.js` (struktura)

```js
.pragma library

var apps = [
  { id: "browser", label: "Przeglądarka", icon: "world",
    cmd: ["chromium", "--kiosk", "--ozone-platform=wayland",
          "--user-data-dir=/home/pi/.config/lounge/chromium",
          "--no-first-run", "--disable-session-crashed-bubble"],
    args: ["https://start.example"] },          // adres z ustawień ma pierwszeństwo
  { id: "files", label: "Pliki", icon: "folder", view: "files" }
  // nowa aplikacja to jeden wpis: id, label, icon, cmd, args
];

var video = { extensions: ["mkv","mp4","avi","mov","webm","m4v","ts","mpg","mpeg","wmv"],
              startDir: "~/Videos", showHidden: false,
              player: ["vlc","--fullscreen","--play-and-exit","--no-video-title-show"] };

var keys  = { home: ["XF86HomePage"], back: ["Escape","BackSpace","XF86Back"] };
var input = { debounceMs: 300 };
var ui    = { clock: true, clock24h: true, layout: "row" };   // row lub grid
var dev   = { fakeApps: false };                               // tryb testowy
```

### `Theme.qml`
Jeden singleton z wartościami: kolor tła, kolor kafla, kolor akcentu (ramka zaznaczenia), kolor tekstu i tekstu drugorzędnego, rodziny czcionek (UI i monospace), rozmiary czcionek, promień zaokrąglenia, odstępy i rozmiary kafli. Wszystkie wymiary w pikselach logicznych, przeliczane przez jedną jednostkę (`Theme.unit`).

### Co można konfigurować
- **Motyw**: kolory, czcionki, rozmiary kafli i odstępów (`Theme.qml`).
- **Aplikacje**: lista kafli (`config.js`), np. YouTube jako kiosk w przeglądarce.
- **File manager**: katalog startowy, filtr rozszerzeń, ukryte pliki.
- **Zachowanie**: adres startowy przeglądarki, klawisze, debounce, zegar.
- **Układ**: kafle w rzędzie lub siatce, tło jednolite lub obraz.

Ikony: własne pliki SVG w `shell/assets/icons/` (białe, bez zależności od czcionki ikon na Pi).

---

## 10. Skalowanie i 4K

- Skala wyjścia ustawiana w kompozytorze: `wlr-randr --output <wyjście> --mode 3840x2160@30Hz --scale 2`. Realizuje to `lounge-apply-display` na podstawie `settings.json`.
- Start: skala 2, czyli logicznie 1920x1080. Quickshell, VLC i przeglądarka dostają skalę od kompozytora.
- UI projektuj w pikselach logicznych: minimalna czcionka listy ok. 28–32 px, kafle duże, odstępy hojne, a ikony w rogu mimo małego rozmiaru czytelne z kanapy (średnica min. ok. 48 px logicznych).
- Wybór 4K@60, 4K@30 lub 1080p zależy od kabla i telewizora. Parametry trzymane w jednym miejscu (`settings.json`).
- Nie zakładaj stałej rozdzielczości w QML: używaj rozmiaru okna i `Theme.unit`.

---

## 11. Pipeline deweloperski i testowy (SSH → Raspberry Pi)

### Założenia
- Kod powstaje na laptopie lub stacjonarce. **Wszystkie testy uruchamiają się na Pi**, na prawdziwym ekranie TV, przez SSH.
- Szybka pętla: zapis pliku, `rsync`, a **Quickshell przeładowuje się sam** (hot reload) w mniej niż sekundę. Restart procesu nie jest potrzebny przy zmianach QML. **[WERYFIKUJ, że obserwowanie plików jest włączone domyślnie i obejmuje wszystkie pliki katalogu konfiguracji, także singletony i `qmldir`; jeśli nie, restart usługi]**
- Launcher działa jako usługa **systemd --user** (`lounge.service`): logi przez `journalctl`, restart jednym poleceniem, automatyczny restart po awarii.
- Konfiguracja systemowa (labwc, usługa, skrypty pomocnicze) wdrażana osobną komendą, bo zmienia się rzadziej niż QML.

### Konfiguracja połączenia
Plik `deploy/pi.env` (w `.gitignore`, wzór w `pi.env.example`) zawiera: `PI_HOST` (np. `lounge.local`), `PI_USER`, nazwę konfiguracji Quickshella (`lounge`), nazwę gniazda Wayland (`WAYLAND_DISPLAY_NAME`, zwykle `wayland-0`), oczekiwaną skalę ekranu do testów, wersję Quickshella do zbudowania (`QS_REF`: tag lub commit), dodatkowe opcje CMake i liczbę równoległych zadań budowania.

Wspólny moduł skryptów (`lib.sh`) wczytuje ten plik i udostępnia trzy funkcje: komenda na Pi bez tty, komenda na Pi z tty (dla `sudo`) oraz komenda na Pi z dostępem do sesji graficznej (ustawia `XDG_RUNTIME_DIR=/run/user/$(id -u)` i `WAYLAND_DISPLAY`). Wszystkie wywołania SSH korzystają ze współdzielonego połączenia (`ControlMaster=auto`, `ControlPersist=10m`), więc kolejne komendy są szybkie.

### Wymagane komendy (Makefile z prefiksem recept zamiast tabulatora, wywołujące skrypty z `deploy/scripts/`)

| Komenda | Wymagane działanie |
|---|---|
| `make setup` | Jednorazowa konfiguracja Pi: instalacja pakietów (labwc, wlr-randr, vlc, chromium, grim, jq, rsync, ccache, git, cmake, ninja, narzędzia i nagłówki Qt6 wraz z wersjami `-private-dev` dla base, declarative i wayland, shadertools, libwayland, wayland-protocols, spirv-tools, libinput-tools; **[WERYFIKUJ nazwy pakietów pod wersję Pi OS]**), wdrożenie konfiguracji systemowej, ustawienie autologinu na konsoli (`raspi-config nonint do_boot_behaviour B2`) i dopisanie do `~/.bash_profile` fragmentu `exec labwc` tylko dla tty1, bez sesji SSH i bez istniejącej sesji Wayland. Dopisanie jest idempotentne (znacznik w pliku) |
| `make build-qs` | Wysyła skrypt budujący na Pi i uruchamia go z tty: klon repozytorium Quickshella (**[WERYFIKUJ adres]**), checkout `QS_REF`, `cmake -GNinja` z `RelWithDebInfo` i `ccache`, budowanie z ograniczoną liczbą zadań (domyślnie 3, żeby uniknąć OOM), `sudo cmake --install`, zapis commita do `~/.lounge-quickshell.rev` |
| `make sync` | Jednorazowy `rsync -az --delete` katalogu `shell/` do `~/.config/quickshell/lounge/` (bez plików edytorów i `.git`). `settings.json` leży poza tym katalogiem, więc nie jest nadpisywany |
| `make watch` | Pierwszy sync, a potem sync po każdej zmianie w `shell/` (`inotifywait -r` na zdarzeniach zapisu, tworzenia, usuwania i przenoszenia, z krótkim opóźnieniem ok. 150 ms). Błąd synchronizacji nie przerywa pętli |
| `make logs` | `journalctl --user -u lounge.service -f` z Pi, domyślnie z ostatnimi 100 liniami |
| `make restart` | `systemctl --user restart lounge.service` i potwierdzenie stanu |
| `make system` | Wdraża `deploy/pi/*`: labwc do `~/.config/labwc/`, usługę do `~/.config/systemd/user/`, skrypty pomocnicze do `~/.local/bin/` (wykonywalne), `daemon-reload`, a potem SIGHUP do labwc (przeładowanie `rc.xml`; **[WERYFIKUJ]**). Zmiana `autostart` wymaga nowej sesji |
| `make session` | Kończy proces labwc; autologin na tty1 startuje sesję od nowa, więc wykonuje się `autostart` |
| `make shot` | Wykonuje zrzut ekranu na Pi (`grim`, z użyciem funkcji sesji graficznej) i kopiuje go przez `scp` do pliku `shot-<czas>.png` |
| `make smoke` | Szybki test stanu systemu (poniżej) |
| `make test` | Test blokady jednej instancji przez IPC (poniżej) |
| `make stop-app` | Odpowiednik Home: `quickshell -c lounge ipc call app home` na Pi |
| `make keys` | `sudo libinput debug-events --show-keycodes` na Pi z tty, do odczytu kodów klawiszy z pilota |
| `make ssh` | Interaktywny shell na Pi przez współdzielone połączenie |
| `make help` | Lista komend z opisami |

### Pliki wdrażane na Pi (wymagania)

**`lounge.service`** (systemd, użytkownika): typ `simple`, `ExecStart=/usr/local/bin/quickshell -c lounge`, `Environment=QT_QPA_PLATFORM=wayland`, `Restart=always`, `RestartSec=1`, `KillMode=control-group`, `StartLimitIntervalSec=0`. Usługa nie jest włączana do automatycznego startu, bo potrzebuje środowiska Wayland; uruchamia ją `autostart` labwc.

**`labwc/autostart`**: importuje `WAYLAND_DISPLAY` do środowiska systemd (`systemctl --user import-environment` oraz `dbus-update-activation-environment --systemd`), wywołuje `lounge-apply-display`, a na końcu `systemctl --user restart lounge.service`.

**`labwc/rc.xml`** (**[WERYFIKUJ składnię pod zainstalowaną wersję labwc, `man labwc-config`]**): bez dekoracji okien i bez przerw między oknami, fokus nie podąża za myszą, skróty: `XF86HomePage` wykonuje `quickshell -c lounge ipc call app home`, `Alt+Home` wykonuje `lounge-stop`, `Alt+F4` zamyka okno z fokusem, reguła dla wszystkich okien: bez dekoracji i maksymalizacja.

**Skrypty pomocnicze** (`lounge-run`, `lounge-stop`, `lounge-status`, `lounge-apply-display`): zachowanie opisane w sekcjach 5 i 8.

### Typowy dzień pracy
1. `make watch` w jednym terminalu, `make logs` w drugim.
2. Edycja w `shell/`, wynik widać od razu na TV. Błędy QML trafiają do logu (Quickshell pokazuje też nakładkę z błędem na ekranie).
3. Test sterowania airmouse na prawdziwym telewizorze.
4. Zmiana labwc, usługi lub skryptów: `make system`, a przy zmianach `autostart` także `make session`.
5. Przed commitem: `make smoke` i `make test`.

### Testy

**`make smoke`** (kod wyjścia 0 oznacza sukces; każda kontrola drukuje `ok` lub `FAIL`):
- połączenie SSH,
- działanie procesu labwc,
- istnienie gniazda Wayland w `/run/user/<uid>/`,
- aktywność `lounge.service`,
- działanie procesu `quickshell`,
- brak linii z `ERROR` w logu usługi z ostatnich 2 minut,
- skala ekranu zgodna z oczekiwaną (`wlr-randr`),
- możliwość wykonania zrzutu ekranu.

**`make test`** (blokada jednej instancji; wymaga `IpcHandler` z sekcji 5 i `dev.fakeApps = true`). Test woła IPC i porównuje odpowiedzi:
1. po `home` i chwili oczekiwania stan to `idle`,
2. `launch fake 30` zwraca `true`,
3. drugie `launch fake 30` zwraca `false`,
4. `status` zwraca `running:fake`,
5. po `home` i kilku sekundach `status` zwraca `idle`.

**Testy ręczne na TV**: lista akceptacyjna w sekcji 12 (nawigacja airmouse, odtwarzanie wideo, przeglądarka, Home, ustawienia, wyłączanie).

**Zrzuty ekranu** (`make shot`) pozwalają porównywać wygląd UI między zmianami bez fotografowania telewizora.

### Zasady wdrożeń
- Nie wdrażaj QML w trakcie działania VLC: hot reload tworzy nowe obiekty launchera. Stan jest adoptowany z `lounge-status`, ale testowanie w trakcie odtwarzania może dawać mylące wyniki.
- Wersja Quickshella jest przypięta przez `QS_REF` w `pi.env`. Faktyczny commit zapisuje się na Pi w `~/.lounge-quickshell.rev`.
- Rollback: `git checkout <commit>` na maszynie deweloperskiej i `make sync`.
- `deploy/pi.env` jest w `.gitignore` (adres Pi i użytkownik nie trafiają do repozytorium).

### Typowe problemy
| Objaw | Co sprawdzić |
|---|---|
| `make logs` nic nie pokazuje | użytkownik w grupie `systemd-journal`; czy usługa została uruchomiona (`systemctl --user status lounge`) |
| `ipc call` zwraca błąd połączenia | czy launcher działa, czy nazwa konfiguracji zgadza się z `-c lounge`, czy `XDG_RUNTIME_DIR` jest ustawione |
| `grim` lub `wlr-randr` nie widzą wyświetlacza | nazwa gniazda (`ls /run/user/1000`) i `WAYLAND_DISPLAY_NAME` w `pi.env` |
| Usługa nie startuje po restarcie Pi | autostart labwc musi zaimportować `WAYLAND_DISPLAY` do środowiska systemd |
| Home nie reaguje | kod klawisza (`make keys`), składnia `rc.xml`, awaryjnie `Alt+Home` |
| Build Quickshella kończy się OOM | zmniejsz liczbę równoległych zadań w `pi.env` |

---

## 12. Kryteria akceptacji

1. Po starcie Pi bez klawiatury i logowania pojawia się menu główne na całym ekranie 4K, czytelne z kanapy.
2. Cała nawigacja działa samymi strzałkami, Enterem i Backiem z airmouse; mysz działa jako dodatek.
3. Menu ma dwa duże kafle aplikacji oraz małe ikony Ustawienia i Wyłącz w rogu; dojście do ikon strzałką w górę.
4. File manager: wejście w podkatalog i powrót Backiem aż do menu; zapamiętane zaznaczenie.
5. Enter na pliku wideo odpala VLC na pełnym ekranie; po filmie lub zamknięciu wraca się do tego samego katalogu i zaznaczenia.
6. **Home zamyka VLC lub przeglądarkę i wraca do ekranu głównego**; Back w przeglądarce cofa stronę. Home bez aplikacji wraca do menu z dowolnego widoku.
7. Gdy działa aplikacja, nie da się uruchomić drugiej ani drugiej instancji tej samej (w tym przy szybkim wielokrotnym Enterze oraz po przeładowaniu launchera).
8. Ikona Wyłącz otwiera potwierdzenie z domyślnym „Anuluj”; „Wyłącz” wyłącza system.
9. Ustawienia: zmiana skali lub trybu z 15-sekundowym potwierdzeniem i automatycznym cofnięciem; ustawienia przetrwają restart.
10. Zmiana koloru akcentu lub dodanie kafla w `config.js` jest widoczna bez zmian w kodzie QML.
11. Awaria Quickshella powoduje jego restart w ciągu kilku sekund (systemd).
12. UI jest ostre i spójne w rozmiarze między launcherem a aplikacjami.
13. Pipeline: `make watch` wdraża zmianę QML w mniej niż 2 sekundy i jest ona widoczna na TV bez restartu; `make smoke` i `make test` przechodzą.

---

## 13. Plan prac

0. **Pipeline i przygotowanie Pi**: `pi.env`, `make setup`, `make build-qs`, pusty `shell.qml` z napisem testowym widocznym na TV, `make watch` i `make logs`. Weryfikacja `make smoke`.
1. **Szkielet launchera**: `shell.qml`, `Theme`, `MainMenu` (kafle, ikony w rogu, strefy fokusu), nawigacja klawiszami.
2. **FileBrowser**: model, nawigacja, pamięć pozycji, filtry.
3. **AppRunner**: `lounge-run`, blokada, adopcja stanu, IPC (`home`, `status`, `launch`), tryb `fakeApps`; `make test`.
4. **VLC i przeglądarka**: prawdziwe komendy, zachowanie procesu przy zamknięciu, Home przez labwc (kod klawisza z `make keys`).
5. **PowerDialog i ustawienia**: potwierdzenie wyłączenia, `settings.json`, ekran ustawień, zmiana ekranu z cofnięciem.
6. **Konfiguracja i motyw**: lista aplikacji z `config.js`, warianty motywu.
7. **Dopracowanie**: debounce, obsługa myszy, obsługa błędów (np. brak pliku), README z instrukcją instalacji i konfiguracji klawiszy.

---

## 14. Ryzyka i otwarte pytania

| Ryzyko | Co sprawdzić i jak złagodzić |
|---|---|
| Za stare Qt na Pi OS | Użyć Trixie; w ostateczności Fedora lub Ubuntu 24.04 dla Pi |
| `FloatingWindow` niedostępne lub zachowuje się inaczej pod labwc | Sprawdzić dokumentację; fallback: zwykłe okno QtQuick |
| Hot reload nie obejmuje singletonów lub `qmldir` | Restart usługi (wstaje w ok. 1 s) |
| Przeglądarka przekazuje okno istniejącemu procesowi (proces kończy się od razu) | Osobny profil, `--no-remote` lub `--user-data-dir`; alternatywnie śledzenie okna zamiast procesu |
| Fokus nie wraca do launchera po zamknięciu aplikacji | Po `finished` aktywować okno (`forceActiveFocus`); ewentualnie ukrywać launcher na czas działania aplikacji |
| `IpcHandler` lub zapis plików (`FileView`) działa inaczej niż w szkicu | Sprawdzić dokumentację; fallback: osobne skrypty pomocnicze wywoływane przez `Process` |
| Składnia `rc.xml` zależy od wersji labwc | `man labwc-config`, test przez `make system` |
| Wydajność 4K@60 na Pi 5 | Test 4K@30 lub 1080p; VLC z dekodowaniem sprzętowym HEVC |
| Różne kody klawiszy w airmouse | Tabela w `config.js`, odczyt kodów przez `make keys` |
| Uprawnienia do `poweroff` i `reboot` | Reguła polkit dla aktywnej sesji lokalnej |
| Format trybu w `wlr-randr` (`@30Hz` czy `@30`) | Sprawdzić `wlr-randr` na Pi i poprawić `lounge-apply-display` |
