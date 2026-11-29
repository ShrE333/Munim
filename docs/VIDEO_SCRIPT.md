# Demo video script (about 3 minutes)

Record each scene separately and join them. Voice-over lines are in quotes; commands to Munim are in **bold**.

## Before recording
- Push, deploy, and install the newly built app.
- Check the microphone: on the Pi, `cd ~/munim-box && bash run.sh --test-audio`.
- Charge the speaker. Place calls only inside calling hours.
- Use the test phone as the customer. Blur phone numbers, and never show Developer settings (it holds the API key).
- Tap the Pi screen if "Munim" is not picked up; it starts listening.

## Script

| Time | On screen | Voice-over and actions |
|---|---|---|
| 0:00 | Shop counter, notebook of udhaar | "Every kirana store gives credit. Much of it is forgotten, and asking for it back is awkward. Medical shops lose customers when one medicine is missing." |
| 0:18 | Photo of the Pi soundbox with its face | "Meet Munim: a talking assistant for the shop. One brain and one ledger behind a soundbox, an app, WhatsApp and phone calls." |
| 0:30 | Box: QR appears | **"Munim, Vishal ke liye 100 rupaye ka khata QR dikhao."** "The shopkeeper just asks." |
| 0:42 | Phone scans, WhatsApp message sent | "The customer scans and sends the message. No new app to install." |
| 0:50 | Box announces, then app Approvals screenshot | **"Approve kar do."** "Nothing enters the book without the shopkeeper. The customer gets a receipt." |
| 1:05 | Box | **"Vishal ko call karo."** "When money is due, Munim makes the call." |
| 1:12 | Video: phone ringing, speaker on | Let the call play. Answer "Ji haan", then **"Haan, link bhej dijiye"**, then **"Teen din mein"**. |
| 1:45 | WhatsApp link arriving during the call | "The payment link arrives while they are still talking." |
| 1:52 | App: call detail with recording, summary, promise date | "The shopkeeper sees the recording, a summary and the promised date. Munim also runs the whole overdue queue, one call at a time, within calling hours and with consent." |
| 2:05 | Payment page, demo button, box announces | "Here we confirm in demo mode, so no real money moves. The ledger updates and the box announces it." |
| 2:15 | Box | **"Medical mode switch karo."** "The same Munim runs a medical shop." |
| 2:20 | WhatsApp: "Do you have Antacid Suspension?" | "Customers get stock answers on WhatsApp instantly." |
| 2:27 | WhatsApp: "Do you have Ambroxol Syrup?" then box alert | "When something is missing, Munim asks the shopkeeper." **"Kal mil jayega."** "The customer gets the date, and a reminder on the day." |
| 2:40 | Box screen: order list | **"Agle mahine kaunsa stock mangana chahiye?"** "It suggests what to order using sales, season and festivals. This demo uses sample sales data." |
| 2:50 | Box | **"Aaj ka dhanda kitna hua?"** "In Hindi, Marathi or English." |
| 2:58 | Architecture slide | "Flutter app and Raspberry Pi soundbox, a FastAPI backend with Neon Postgres, WhatsApp through WAHA, calls through Bolna, Indian language voice from Sarvam, and an open model on Groq for understanding." |
| 3:10 | Logo and team | "Paytm records the payment. Munim goes and collects it." |

## Say it accurately
- Payments in the video are a demo confirmation. Paytm checkout is coded but not active.
- Stock history is sample data; season and festival boosts are planning assumptions.
- Languages shown and tested: Hindi, Marathi, English.
