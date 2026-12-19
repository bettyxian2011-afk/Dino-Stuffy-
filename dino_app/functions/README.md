# Deep Time IUCN function

`lookupIucnSpecies` makes an authenticated, on-demand IUCN Red List v4 lookup.
The IUCN token is a Firebase Secret Manager secret and is never bundled with
the Flutter app. The function returns a compact current-assessment summary;
it does not bulk-download or write IUCN records to Firestore.

Use the function only within the scope of the approved IUCN API request.
IUCN's terms govern display, redistribution, caching, and attribution.

## Local emulator

Install a JDK supported by your Firebase CLI (this setup was verified with
JDK 25), then start the local emulators:

```sh
cd dino_app
firebase emulators:start --only auth,functions,firestore,storage --project demo-strata-local
```

The IUCN key is loaded from `functions/.secret.local`, which is excluded from
Git. Run Flutter with `--dart-define=USE_FIREBASE_EMULATORS=true` and use the
Auth emulator to sign in. Auth, Firestore, Functions, and Storage connect to
local emulators under the `demo-strata-local` demo project. The function still
makes its intended read-only request to IUCN; no Firebase production service
is contacted.

From `dino_app/`, launch the app against those emulators with:

```sh
flutter run --dart-define=USE_FIREBASE_EMULATORS=true -d <device>
```

## Later migration

The function already uses `defineSecret('IUCN_API_KEY')`, so the server code can
move to Firebase Secret Manager later without exposing the key to Flutter.
Deployment and paid cloud services are intentionally not part of local setup.
