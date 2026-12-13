# Konekte ak Google epi debloke ak anprent

Kòd la deja nan app la. Pou bouton "Kontinye ak Google" mache, gen 3 etap pou fè nan kont Google ak Supabase (se ou ki pou fè yo, paske se kont pa w). Anprent lan pa bezwen okenn konfig: li mache touswit.

## 1. Jwenn SHA-1 laptop ou

Nan PowerShell, nan dosye pwojè a:

```powershell
cd C:\Users\faitz\Downloads\CommercHaiti\android
.\gradlew signingReport
```

Chèche liy `Variant: debug`, epi kopye liy `SHA1:` ki anba l (egzanp `AB:CD:...`). SHA-256 ou a deja konnen:
`E2:05:A9:2F:46:68:4E:2B:D3:1E:78:F3:0B:26:02:13:14:24:F9:A8:7A:D0:6E:EB:8A:4C:1F:8E:71:3B:93:08`

Si gradlew pa mache, sa a bay menm bagay la:

```powershell
keytool -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
```

## 2. Google Cloud Console

Ale sou https://console.cloud.google.com

1. Anlè a gòch, chwazi yon pwojè. Si ou te kreye yon pwojè Firebase pou notifikasyon yo, chwazi l (se menm pwojè a). Sinon klike "Nouveau projet", non: `CommercHaiti`.
2. Meni > **Google Auth Platform** (oswa "API et services > Écran de consentement OAuth").
   - Non app la: `CommercHaiti`, imèl sipò: imèl ou.
   - Audience / Type: **Externe**.
   - Pandan tès yo, ajoute imèl moun k ap teste yo nan "Utilisateurs test". Lè w pare pou tout moun, klike "Publier l'application".
3. **Clients > Créer un client**, tip **Application Web**:
   - Non: `CommercHaiti Supabase`
   - "URI de redirection autorisés": `https://zdqkifxrkcgjboanqltv.supabase.co/auth/v1/callback`
   - Kreye, epi kopye **ID client** la (fini ak `.apps.googleusercontent.com`) ak **Code secret** la.
4. **Clients > Créer un client** ankò, tip **Android**:
   - Non pakè: `com.example.commerchaiti`
   - Empreinte SHA-1: sa ou te kopye nan etap 1.
   - Kreye. (Pa gen anyen pou kopye isit la.)

## 3. Supabase

Ale sou https://supabase.com/dashboard/project/zdqkifxrkcgjboanqltv/auth/providers

1. Louvri **Google**, aktive l (Enable).
2. "Client IDs": kole ID client **Web** la.
3. "Client Secret": kole Code secret la.
4. Sove (Save).

## 4. Mete ID client Web la nan app la

Nan `lib/constants/google_config.dart`, mete ID client **Web** la (pa sekrè a):

```dart
const String kGoogleWebClientId = '123456-abc.apps.googleusercontent.com';
```

(Oswa voye ID sa a ban mwen, m ap mete l. Li pa sekrè, li ka rete nan kòd la.)

## Lè w ap chanje non pakè a oswa pibliye sou Play Store

- Kreye yon lòt client **Android** nan Google Cloud ak nouvo non pakè a.
- Ajoute SHA-1 kle release la, epi SHA-1 "App signing key" Play Console la (Play Console > Test et publication > Intégrité de l'application).
- Pa gen anyen pou chanje nan kòd la pou sa.

## Kijan sa mache pou moun k ap itilize app la

- **Sesyon**: yon moun ki konekte yon fwa pa bezwen retape imèl ak modpas li ankò. App la sonje l menm si li fèmen app la oswa etenn telefòn nan. Se sèlman si li klike "Dekonekte" li pou konekte ankò.
- **Google**: premye fwa, Google mande l chwazi kont li, epi app la mande nimewo telefòn li (ak adrès li si se yon kliyan). Apre sa, yon sèl klik sifi.
- **Anprent**: nan Paramèt > Sekirite > "Debloke ak anprent". Lè l aktive, app la mande anprent (oswa figi / kòd telefòn nan) chak fwa yo louvri l. Si moun nan dekonekte, li dwe konekte ankò ak imèl oswa Google, epi anprent lan ap sèvi ankò pou ouvèti apre yo.
