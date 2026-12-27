# Aktualizacje systemu — Arch Linux, Plasma 6

Widżet sprawdza dostępność aktualizacji oficjalnych repozytoriów, AUR oraz
Flatpaków systemowych i użytkownika. Nie myli błędów sprawdzania z pustą listą.

`0.1.0` to pierwsza beta i pierwsze wydanie przygotowane do dystrybucji w AUR.
Wydania `2.x` były wersjami alfa; ich tagi pozostają w historii projektu.
Numer `1.0.0` jest zarezerwowany dla pierwszego wydania stabilnego.

## Instalacja widżetu z ZIP

Rozpakuj ZIP i przejdź do katalogu `arch-update-monitor-*`. Na koncie użytkownika
Plasma, **bez `sudo`**, uruchom:

```bash
bash install.sh
```

Wymagania: Arch Linux, Plasma 6, `kpackage`, `python`, `pacman-contrib`,
`konsole` i `util-linux`. Do aktualizacji pacmana i AUR potrzebujesz także
skonfigurowanego Timeshift i `sudo`; `paru` i Flatpak są opcjonalne.

Dodaj „Aktualizacje systemu” z listy widżetów Plasma. Nowe instalacje używają
identyfikatora `org.lunalith.updatemonitor`; instalator zachowuje starszy
identyfikator `org.patryk.updatemonitor`, jeśli to on jest już zainstalowany.
Polecenie `bash install.sh --new-widget` pozwala zainstalować nowy identyfikator
obok starego. Po aktualizacji widżetu możesz wczytać nową wersję poleceniem
`systemctl --user restart plasma-plasmashell.service`.

**ZIP instaluje tylko widżet.** Wbudowane aktualizatory z GitHuba oraz opcje
instalacji i usuwania usług jako root zostały wycofane. Nowe instalacje i
aktualizacje usług są obsługiwane przez pakiet Arch. Dotychczas zainstalowane
usługi działają dalej w starej wersji: aktualizacja samych plików widżetu
nie podmienia ich ani nie usuwa starego aktualizatora usług z dysku. Do czasu
migracji nie używaj opcji automatycznej aktualizacji widżetu ani przycisku
**Aktualizuj usługi** ze starszych wersji.

Odinstalowanie widżetu: `kpackagetool6 -t Plasma/Applet -r org.lunalith.updatemonitor`
lub ten sam przepis z identyfikatorem starszej instalacji.

## Ręczne aktualizacje pakietów

- **Aktualizuj wszystko**: pacman i Flatpak w panelu, jeśli zainstalowano
  część systemową, lub pełny przebieg z przeglądem AUR w Konsole.
- **Aktualizuj źródło**: aktualizuje wybraną grupę. Oficjalnych pakietów nie
  wybiera się pojedynczo, bo Arch nie wspiera częściowych aktualizacji.
- **Aktualizuj Flatpak**: obejmuje instalacje systemową i użytkownika. W
  wierszach AUR i Flatpak można wybrać pojedynczy pakiet. AUR zawsze
  poprzedza pełny `pacman -Syu`.

Flatpak pokazuje przebieg w panelu. Aktualizacja pacmana w panelu wymaga
zainstalowanej usługi i autoryzacji w KDE. Ten tryb nie zadaje pytań
interaktywnych. Wybierz Konsole, aby odpowiadać na pytania pacmana, przejrzeć
AUR lub uruchomić aktualizację bez usługi. Przycisk **Dziennik** otwiera wpisy
automatu. `NO_COLOR=1` wyłącza kolory interfejsu terminalowego widżetu.

Przed pacmanem program zleca Timeshift migawkę dzienną (`D`) bez opisu. Brak
migawki zatrzymuje przebieg. Liczbę kopii ustawisz w **Kopie Timeshift →
Ustawienia → Harmonogram → Codziennie**. Starsze migawki z opisami
`auto-update …` lub `manual-update …` mogą być pomijane przez rotację.

Blokada logind powstrzymuje zwykłe zamknięcie i restart podczas pracy
pacmana (w tym hooków initramfs) oraz etapu AUR. Nie chroni przed wymuszonym
restartem. Widżet nie usuwa `db.lck`: pokazuje ostrzeżenie, gdy plik istnieje,
ale nie widać procesu pacmana.

Pacman działa w angielskiej lokalizacji, aby rozpoznawać jego komunikaty
o błędach niezależnie od ustawień sesji. Jeśli zgłosi błąd mimo zerowego
kodu wyjścia, przebieg nie jest uznawany za udany. Pakiety mogły już zostać
zainstalowane — sprawdź log i wynik budowania initramfs przed restartem.
Program nie restartuje systemu, nie usuwa osieroconych pakietów ani nie
scala `.pacnew`; te ostatnie możesz sprawdzić przez `sudo pacdiff`.

## Opcjonalny harmonogram

Jeśli masz zainstalowane usługi, wybierz **Włącz…** i potwierdź autoryzację.
Timer uruchamia pacmana i Flatpak codziennie między 13:00 a 13:45; może
nadrobić zaległy termin. AUR pozostaje ręczny. Wyłączenie harmonogramu nie
przerywa aktualizacji w toku i nie wyłącza aktualizacji ręcznych.

Nowa wersja usługi pomija termin, gdy na skonfigurowanym koncie już trwa
ręczna aktualizacja uruchomiona z widżetu. Limit czasu dotyczy m.in. kopii
Timeshift, ale systemd nie kończy pacmana po przekroczeniu limitu całej usługi.

```bash
systemctl list-timers arch-auto-update.timer
journalctl -u arch-auto-update.service -n 200
```

## Wydanie ZIP

Ustaw `KPlugin.Version` w `metadata.json`. GitHub Actions po wypchnięciu
pasującego tagu (np. `v0.1.0`) publikuje ZIP z widżetem pod oboma
identyfikatorami, osobny plik `.plasmoid` i archiwum źródeł dla AUR.
Wydania `0.x` są oznaczane jako bety (pre-release). Do lokalnej weryfikacji
uruchom `python3 build_zip.py`.
ZIP nie zawiera usług, skryptów instalowanych jako root ani starego klucza
aktualizacji.

## Pakiety Arch

### Repozytorium pacmana (beta)

Repozytorium `[lunalith-beta]` zawiera dwie paczki podpisane kluczem wydawcy.
Najpierw pobierz klucz publiczny i sprawdź jego pełny odcisk:

```bash
curl -fLO https://lunalith.github.io/arch-update-monitor/lunalith-beta.gpg
gpg --show-keys --fingerprint lunalith-beta.gpg
```

Oczekiwany odcisk to `CD51 FDA7 82BE 2171 D8DC F0B4 B160 F4C4 824C 83F0`.
Przed dodaniem klucza do zaufanych porównaj odcisk z niezależnym, zaufanym
źródłem. Po weryfikacji:

```bash
sudo pacman-key --add lunalith-beta.gpg
sudo pacman-key --lsign-key CD51FDA782BE2171D8DCF0B4B160F4C4824C83F0
```

Na końcu `/etc/pacman.conf`, **za oficjalnymi repozytoriami**, dodaj:

```ini
[lunalith-beta]
SigLevel = Required TrustedOnly
Server = https://lunalith.github.io/arch-update-monitor/beta
```

Zainstaluj sam widżet przez `sudo pacman -Syu arch-update-monitor` albo dodaj
do tego polecenia `arch-update-monitor-system`, jeśli chcesz też usługi.
Kolejne bety dostaniesz przez zwykłe `sudo pacman -Syu`. Instalacja nie
włącza harmonogramu. Przy przejściu z ZIP-a skorzystaj z instrukcji migracji
poniżej.

### Budowanie lokalne

Na Arch Linux z `base-devel` uruchom `bash packaging/arch/build.sh --sign`
(opcjonalnie dodaj `--key IDENTYFIKATOR`). `makepkg` sprawdza sumę lokalnego
archiwum źródeł, uruchamia testy i zapisuje pakiety z podpisami `.sig` w
`dist/arch/`. Do budowania opublikowanej wersji uruchom `makepkg` w
`packaging/arch/`: ten przepis pobiera archiwum źródeł z wydania na GitHubie
i weryfikuje jego SHA-256. Pakiety mają `epoch=1`, żeby pacman aktualizował
również instalacje z wersji alfa z numerami `2.x`.

- `arch-update-monitor` instaluje widżet w `/usr/share/plasma/plasmoids/`.
- `arch-update-monitor-system` jest opcjonalny: dodaje usługi oraz
  harmonogram, ale niczego nie uruchamia ani nie włącza automatycznie.

Zainstaluj wybrane pliki `.pkg.tar.zst` poleceniem `sudo pacman -U`. Jeśli
pacman nie zna podpisu, zweryfikuj odcisk klucza wydawcy niezależnym kanałem
i dodaj ten klucz do swojej bazy zaufania; nie wyłączaj weryfikacji podpisów.

Aby widżet mógł czytać log pacmana z panelu, dodaj konto do grupy
`arch-update-monitor` i zaloguj się ponownie. Grupa daje dostęp do logu, nie
zastępuje autoryzacji KDE. Do uruchamiania **harmonogramu** ustaw `UPDATE_UID`
w `/etc/arch-auto-update.conf` na UID odpowiedniego użytkownika (sprawdź
`id -u` na jego koncie); aktualizacja z panelu nie wymaga ustawiania UID.
Jeśli pacman utworzy plik `.pacnew`, zachowaj lub scal swoje ustawienia.

### Publikowanie kolejnej bety

Po zbudowaniu i podpisaniu obu pakietów z tej samej wersji uruchom
`bash packaging/arch/repo.sh NOWY_KATALOG ODCISK_KLUCZA PAKIET_WIDŻETU PAKIET_USŁUG`.
Skrypt sprawdza podpisy pakietów i podpisuje bazę. W osobnym drzewie roboczym
gałęzi `gh-pages` skopiuj nowe pakiety, podpisy oraz bazy z tego katalogu,
zachowując poprzednie pliki pakietów dla klientów ze starszą kopią bazy.
Zatwierdź i wypchnij aktualizację `gh-pages`. Klucz prywatny pozostaje lokalnie.

### Migracja z wersji ZIP

Poczekaj, aż wszystkie aktualizacje się zakończą. Jeśli migrujesz usługi,
zatrzymaj i wyłącz stary timer. Przed instalacją odłóż poza
`/etc/systemd/system/` kopie `arch-auto-update.service`,
`arch-update-panel.service` i `arch-auto-update.timer` z dawnego instalatora:
inaczej przesłonią wersje z pakietu. Zachowaj `/etc/arch-auto-update.conf`.
Po instalacji sprawdź `systemctl show -p FragmentPath` dla tych jednostek:
powinny pochodzić z `/usr/lib/systemd/system/`. Włącz harmonogram ponownie
tylko jeśli chcesz z niego korzystać. Stary mechanizm aktualizacji usług
nie będzie potrzebny; po sprawdzeniu migracji administrator może wycofać
`/usr/local/lib/arch-update-monitor/system-update` oraz związany z nim
`release-key.gpg` i nieużywane kopie poleceń dawnej instalacji z `/usr/local/bin/`.

Przenieś starą lokalną kopię katalogu `org.lunalith.updatemonitor` poza
`~/.local/share/plasma/plasmoids/` (lub odpowiedni `$XDG_DATA_HOME`) i
uruchom ponownie Plasmę. Ten sam identyfikator zachowuje miejsce i ustawienia
widżetu. Jeśli stary widżet ma identyfikator `org.patryk.updatemonitor`, dodaj
nowy widżet do panelu ręcznie; to inny identyfikator.

Licencja widżetu: GPL-3.0-or-later; jej tekst jest w `LICENSE.txt`.
