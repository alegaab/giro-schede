# Giro Schede

Giro Schede porta in Safari il gesto di `⌘Tab` di macOS, usando `⌃Tab` per passare tra le schede della finestra corrente. Il pannello compatto mostra l’anteprima grande della scheda evidenziata e le miniature delle schede vicine. Usa AppKit e SwiftUI e segue l’aspetto di macOS.

![Pannello compatto di Giro Schede in modalità scura, con cinque schede di esempio](docs/pannello.png)

[Scarica Giro Schede per macOS](https://github.com/alegaab/giro-schede/releases/latest)

## Configurazione

Serve macOS 13 o successivo. La build locale funziona su Apple Silicon e Intel.

1. Estrai l’archivio e sposta **GiroSchede.app** in **Applicazioni**. Apri l’app da lì. La sua icona appare nella barra dei menu.
2. In **Safari → Impostazioni → Avanzate**, attiva le funzionalità per gli sviluppatori. Poi in **Sviluppatore** abilita l’opzione per consentire le estensioni non firmate. La build è firmata ad hoc per uso locale e Safari azzera questa opzione quando esci dal browser. [Istruzioni Apple per le estensioni native di Safari](https://developer.apple.com/documentation/safariservices/building-a-safari-app-extension).
3. In **Safari → Impostazioni → Estensioni**, attiva **Giro Schede**. Consenti l’accesso ai siti di cui vuoi vedere titolo e anteprima.
4. Apri **Configurazione** dall’icona di Giro Schede nella barra dei menu e concedi **Accessibilità**. Se l’app indica che la scorciatoia è ancora da configurare, verifica **Impostazioni di Sistema → Privacy e sicurezza → Monitoraggio input**. Tieni Giro Schede aperta quando usi Safari.

In **Configurazione**, disattiva **Mostra l’icona nella barra dei menu** per nasconderla. La scorciatoia continua a funzionare mentre Giro Schede è aperta. Per ripristinare l’icona o uscire dall’app, riapri **GiroSchede.app** da **Applicazioni**.

## Comandi

| Gesto | Risultato |
|---|---|
| `⌃Tab` e rilascio rapido | Torna alla scheda visitata in precedenza. |
| Tieni premuto `⌃` e premi `Tab` più volte | Mostra il pannello e scorre le schede, a partire dalle ultime visitate. |
| `⌃⇧Tab` oppure `←` nel pannello | Scorre in direzione inversa. |
| Rilascia `⌃`, premi `Invio` o fai clic su una miniatura | Apre la scheda evidenziata. |
| `Esc` | Chiude il pannello. |

Il pulsante dell’estensione nella barra di Safari apre anche un elenco di schede selezionabile con il mouse. Le schede che Giro Schede deve ancora osservare seguono l’ordine della barra di Safari dopo quelle recenti.

Le anteprime provengono dal contenuto già visualizzato in Safari. L’app riusa in memoria le ultime immagini disponibili. Una scheda in sospensione, una pagina interna, un sito a cui hai negato l’accesso o una scheda privata può apparire senza anteprima. I titoli delle pagine private sono sostituiti con etichette generiche. Il collegamento tra app ed estensione usa una connessione autenticata sul Mac, aperta solo mentre scegli una scheda. Giro Schede non salva le immagini su disco e non le invia a servizi esterni.

## Se Safari mostra più copie

Safari può trovare l’estensione anche dentro un’altra copia di Giro Schede, per esempio quella estratta dallo ZIP o avviata da Xcode. Chiudi le copie di prova, archivia o rimuovi i bundle duplicati e riapri la copia in **Applicazioni**. In **Safari → Impostazioni → Estensioni** verifica che ci sia una sola voce **Giro Schede** attiva. Controlla poi la finestra **Configurazione** per vedere lo stato della scorciatoia.

## Aprire il progetto

Apri `GiroSchede.xcodeproj`, seleziona lo schema **GiroSchede** e scegli **Product → Run**. Il progetto include sia l’app sia l’estensione. XcodeGen serve soltanto per rigenerare il file di progetto a partire da `project.yml`.

Per firmare con una tua identità Apple, configura la stessa squadra di sviluppo su entrambi i target. Se adotti identificatori di bundle diversi, aggiorna anche `Bridge.extensionID` in `Shared/Bridge.swift`.
