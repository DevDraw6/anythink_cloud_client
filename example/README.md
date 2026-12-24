# Coin shop

A game shop built on `anythink_cloud_client`, with coins, purchases and a
verified App Store subscription. `flutter run` starts a demo that needs no
project or account.

Open the **Break it** tab to act out three payment failures: losing the
connection while paying, spending the same coins on two phones, and closing the
app before a purchase is verified. They run the app's real payment code.

| File | What it shows |
| --- | --- |
| `lib/coin_ledger.dart` | A safe balance without multi-step transactions |
| `lib/subscriptions.dart` | Finishing a purchase only once it is verified |
| `test/coins_test.dart` | 300 payments from three phones on a bad network |

**Not for production as it is:** the ledger prevents accidents, not cheating. A
modified app could give itself coins, so a real game must award them from a
trusted server.

See the [package README](../README.md#example-app) to use a real project.
