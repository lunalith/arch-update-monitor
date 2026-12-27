# Aktualizacje systemu — Arch Linux, Plasma 6

Tryb domyślny: **aktualizacje ręczne z panelu**. Widżet sprawdza aktualizacje
oficjalnych repozytoriów, AUR oraz Flatpaków systemowych i użytkownika.
Nie traktuje błędów sprawdzania jako pustych list.

## Instalacja z ZIP

Rozpakuj ZIP i w terminalu przejdź do wypakowanego katalogu `arch-update-monitor-*`.
Zaloguj się na konto, na którym używasz Plasma, a następnie uruchom:

```bash
bash install.sh
```

To instaluje widżet bez `sudo`. Dodaj „Aktualizacje systemu” z listy widżetów
Plasma. Wymagania: **Arch Linux, Plasma 6**, pakiety `python`, `pacman-contrib`
i `konsole`. Do aktualizacji pacmana i AUR z widżetu jest też potrzebny
zainstalowany i skonfigurowany Timeshift. `paru` i Flatpak są opcjonalne.

Nowe instalacje używają identyfikatora `org.lunalith.updatemonitor`. Jeśli masz
już `org.patryk.updatemonitor`, instalator z ZIP-a i samoaktualizacja zachowują
dotychczasową wtyczkę, jej położenie i ustawienia. Aby celowo dodać nową
wtyczkę obok starej, użyj `bash install.sh --new-widget`; nie zmienia to panelu.

Jeśli chcesz **uruchamiać pacmana w panelu z systemowym oknem autoryzacji lub
korzystać z opcjonalnego automatu**, wymagane są `jq` i działający Timeshift.
Z konta użytkownika Plasma uruchom:

```bash
bash install.sh --with-system
```

Wariant poprosi o `sudo`, zainstaluje usługę i przypisze ją do konta
wywołującego `sudo`. Jeśli brakuje `jq`, w terminalu zaproponuje instalację
przez `pacman -S --needed jq`, bez odświeżania baz i bez aktualizacji systemu.
Zwykła instalacja widżetu nie wymaga `jq`. Jeśli pacman nie może pobrać pakietu
z aktualnie używanej bazy, wykonaj osobno pełną aktualizację z `jq` poleceniem
`sudo pacman -Syu --needed jq` i ponów instalację usług.

Instalator nie modyfikuje `sudoers` i nie włącza harmonogramu. Jeżeli wykryje
starszą regułę `99-pacman-paru`, przerwie instalację części systemowej.

Gdy Plasma po aktualizacji widżetu nadal pokazuje stary wygląd, wyloguj się
i zaloguj ponownie albo wykonaj `systemctl --user restart plasma-plasmashell.service`.
Dla wersji 2.2 i starszych wgraj nowszy ZIP jednorazowo tym samym poleceniem.

## Aktualizacje samego widżetu

W **Konfiguruj → Ogólne** włącz **Automatycznie aktualizuj sam widżet z GitHuba**.
Domyślnie przełącznik jest wyłączony. Po włączeniu widżet sprawdza stabilne wydania
przy uruchomieniu i co 12 godzin, kiedy działa Plasma. Można też ręcznie kliknąć
**Sprawdź widżet** w rozwijanym panelu.

Widżet pobiera ZIP z repozytorium `kurzejapatryk/arch-update-monitor`, weryfikuje
rozmiar i sumę SHA-256 z GitHub Releases, a następnie instaluje tylko pliki
widżetu w katalogu użytkownika. Nie uruchamia pobranego `install.sh`, nie
wymaga `sudo` i nie modyfikuje usług systemowych. Po udanej instalacji użyj
przycisku **Zresetuj Plasmę**, żeby wczytać nową wersję bez wylogowania. Panel
i pulpit na chwilę znikną, ale otwarte aplikacje pozostaną uruchomione. Jeśli
starsza wersja widżetu nie pokazuje przycisku, użyj polecenia restartu podanego
w sekcji instalacji.

### Podpisane aktualizacje usług

Jednorazowo uruchom `sudo bash install.sh --system` z nowego wydania, któremu
ufasz. Instaluje ono lokalny mechanizm aktualizacji i publiczny klucz wydawcy
Lunalith (odcisk `F60C 6F6F 0412 FE46 49C1 B0D1 D863 B9B3 3996 F62C`).
Jeśli przy sprawdzaniu wydania widżet znajdzie nowszy pakiet usług wraz
z podpisem, pokaże **Aktualizuj usługi**. Kliknięcie wymaga potwierdzenia
administratorowi w KDE. Lokalny instalator sprawdza podpis jeszcze przed
zapisem plików systemowych, odrzuca starsze wersje i nie uruchamia pobranego
`install.sh`. Nie zmienia konta przypisanego do usługi ani stanu harmonogramu.
Aktualizacja samego widżetu nadal może działać automatycznie; aktualizacje
usług zawsze wymagają osobnego kliknięcia i autoryzacji.

## Ręcznie

- **Aktualizuj wszystko**: pacman i Flatpak w panelu albo pełny przebieg z
  przeglądem AUR w Konsole.
- **Aktualizuj źródło**: uruchamia wybraną grupę. Oficjalnych aktualizacji nie
  wybiera się pojedynczo, bo Arch nie wspiera częściowych aktualizacji.
- **Aktualizuj Flatpak**: obejmuje instalację systemową i użytkownika, widoczne
  razem w jednym kafelku. Przy każdym pakiecie podano zakres instalacji.
- **Przycisk w wierszu AUR lub Flatpak**: aktualizuje tylko wybrany pakiet w tym
  źródle. Przy AUR najpierw wykonywany jest pełny `pacman -Syu`.

Flatpak pokazuje przebieg w panelu. Jeśli zainstalowano część systemową, można
także uruchomić pacmana w panelu: po potwierdzeniu zakresu systemowe okno KDE
autoryzuje usługę Timeshift → pacman, a panel pokazuje log na żywo. Ten tryb nie
zbiera haseł ani nie odpowiada interaktywnie na pytania. Wybierz Konsole, aby
przejrzeć AUR, odpowiadać na pytania pacmana albo uruchomić wszystko razem z AUR.
Instalator nie dodaje wyjątków bez hasła. Brak kopii Timeshift zatrzymuje
przebieg przed pacmanem. Skrypt nie usuwa osieroconych pakietów, nie scala
plików `.pacnew` i nie restartuje systemu. Wyłączenie harmonogramu nie blokuje
aktualizacji uruchamianych ręcznie.

Podczas pracy pacmana (wraz z hookami, np. budowaniem initramfs) oraz podczas
etapu AUR widżet lub usługa używa blokady logind dla zwykłego zamknięcia i
restartu systemu. Blokada znika wraz z końcem etapu i nie chroni przed
wymuszonym restartem. Gdy widżet widzi `db.lck`, lecz nie wykrywa pacmana,
pokazuje ostrzeżenie zamiast animacji aktualizacji i nie usuwa pliku sam.

W Konsole widzisz kolejne etapy i ich wyniki. Pytania oraz komunikaty
menedżerów pakietów pozostają w oryginalnej formie. Przycisk **Dziennik**
otwiera ostatnie wpisy automatu. Aby wyłączyć kolory interfejsu w terminalu,
ustaw `NO_COLOR=1`; przekierowane wyjście nie zawiera kolorów interfejsu.

## Kopie Timeshift

Przed aktualizacją pacmana widżet lub usługa zleca Timeshift migawkę dzienną
(`D`) bez opisu. Liczbę zachowywanych kopii ustawisz w **Kopie Timeshift →
Ustawienia → Harmonogram → Codziennie**. Starsze migawki z opisami
`auto-update …` lub `manual-update …` mogą być pomijane przez rotację Timeshift.
Instalator ich nie usuwa; usuń je w Timeshift dopiero po sprawdzeniu, że masz
inny punkt przywracania.

Jeśli masz starszą część systemową bez podpisanych aktualizacji, odśwież ją
raz z nowego ZIP-a poleceniem `sudo bash install.sh --system`. Późniejsze
podpisane wydania usług możesz instalować z widżetu.

## Opcjonalny automat

W panelu wybierz **Włącz…** i potwierdź autoryzację systemową. Timer uruchamia
pełny `pacman -Syu` i obie instalacje Flatpak codziennie od 13:00 do 13:45.
**AUR zawsze zostaje ręczny.** Timer może nadrobić zaległy termin po włączeniu.
Wyłączenie harmonogramu nie przerywa już rozpoczętej aktualizacji. Wynik i aktualny
etap pokazuje widżet; pełne szczegóły są w dzienniku.

```bash
systemctl list-timers arch-auto-update.timer
journalctl -u arch-auto-update.service -n 200
/usr/local/bin/arch_update_check.sh --status
sudo pacdiff
```

Odinstalowanie usługi: `sudo bash install.sh --uninstall`. Odinstalowanie widżetu:
`kpackagetool6 -t Plasma/Applet -r org.lunalith.updatemonitor` jako użytkownik
(starsze instalacje: `org.patryk.updatemonitor`).

Licencja widżetu: GPL-3.0-or-later; jej pełny tekst jest dołączony do ZIP-a
jako `LICENSE.txt`.

## Publikowanie wydania

Zaktualizuj `KPlugin.Version` w `metadata.json` widżetu, zatwierdź i wypchnij
zmiany do `main`. Następnie utwórz i wypchnij tag zgodny z wersją, np.:

```bash
git tag v2.4.1
git push origin v2.4.1
```

GitHub Actions sprawdza zgodność tagu z wersją, buduje ZIP z obiema wersjami
identyfikatora widżetu i dołącza go do wydania na GitHub Releases. Zwykły push
bez tagu nie publikuje wydania. Do lokalnego sprawdzenia paczki można użyć
`python3 build_zip.py`; plik pojawi się w `dist/`.

Pakiet usług podpisuje wydawca lokalnie z drzewa dokładnie odpowiadającego
tagowi, np. dla `v2.5.0`:

```bash
python3 build_zip.py --system
gpg --homedir "$HOME/.local/share/lunalith-release-signing" \
  --local-user F60C6F6F0412FE4649C1B0D1D863B9B33996F62C \
  --detach-sign dist/arch-update-monitor-system-2.5.0.zip
gh release upload v2.5.0 dist/arch-update-monitor-system-2.5.0.zip \
  dist/arch-update-monitor-system-2.5.0.zip.sig
```

Klucz prywatny nie trafia do repozytorium ani GitHub Actions. Bez opublikowania
obu plików wydanie działa tylko jako aktualizacja widżetu. Zmiana klucza
wymaga ponownego zaufanego uruchomienia instalatora części systemowej.
