# PunekarPass — Product & Technical Plan (v0.1, draft for review)

> One app for getting around Pune by **Metro + PMPML bus + shared auto**: plan the trip, buy one combined ticket, get help in your own language, and see buses that are actually tracked.
>
> Status: **planning only, nothing built yet.** Section 0 is the plan for the hackathon build and takes priority over anything later in this file that disagrees with it. Sections 1–9 describe the full long-term vision.

---

## 0. Hackathon build (GDG Pune × Pune Metro Pink Line), demo tomorrow

### 0.1 Decisions (from your answers)
| Topic | Decision |
|---|---|
| Purpose | Hackathon demo. It must work reliably tomorrow, so we keep things simple |
| Apps | **Commuter app only.** No partner app and no ops app. Crew tracking and AI detection are *shown inside the commuter app* using simulated data |
| Backend | **No custom backend.** Network data ships with the app as JSON. Tickets and preferences are stored on the device. **Firebase Hosting** (free Spark plan) serves the web demo URL |
| Maps | `flutter_map` + free OSM tiles. Free OSRM demo server for walking paths. Free Nominatim for searching places beyond our curated list |
| AI | **Gemini** for assistant chat, voice input (sending audio straight to Gemini), sign translation (vision), and trip explanations in Hindi and Marathi |
| Route planning | **Hybrid** (see 0.3). Gemini understands the request and explains the route. A small Dart route planner works out the route itself, so we don't get made-up bus numbers or times |
| Languages | App UI in **English**. The **assistant and the sign translator ask for a language every time they open**: English / हिंदी / मराठी |
| Shared-auto hubs | As proposed in §5 F6 (Kharadi → Ramwadi, Hadapsar → Hadapsar Gadital) |
| AI-detected changes | Published automatically with an "AI-detected" badge; a person corrects them only if they're wrong |
| Crew tracking without a QR scan | Duty hours only, with consent (described in the pitch; simulated in the demo) |
| Bus data | About 30 curated routes around the 5 hubs and Pink Line feeders. Live buses are simulated |
| Branding | "PunekarPass". Pune Metro–style colours with the **Pink Line as the hero colour**. No official logos |

### 0.2 Platform reality for tomorrow
This Mac has **Chrome but no Xcode and no Android Studio**, and Flutter isn't installed yet.
- **Main demo target: Flutter Web.** We deploy it to Firebase Hosting and open the URL **on a phone's browser**. Over HTTPS, the phone browser gives us the camera (sign translator), the microphone (voice) and GPS. No app store, no installation.
- Android APK: only if Android Studio gets installed tonight (about 1 hour of setup). iOS: skip, because it needs Xcode (about 15 GB).

### 0.3 How route planning works (Gemini + code)
A route planned by the LLM alone would sometimes invent bus numbers, stops or timings. That would be a bad thing to happen in front of the judges. So the work is split:
1. **Gemini (structured JSON output)** turns free text in any of the three languages into `{origin, destination, stopover?, time?}`. Example: "Mala Balewadi Phata varun Panchshil Towers la jaycha aahe" → origin and destination.
2. **Place lookup:** first a curated list of about 80 Pune landmarks and offices, then Nominatim as a fallback.
3. **Dart route planner** (runs on the device, a few hundred lines). It works over a graph built from the bundled data: metro (3 lines, interchange at District Court), curated bus routes with headways, shared-auto routes, and walking links (≤ 1 km between stops). Dijkstra / RAPTOR-lite, with costs for time, changes and walking. It returns 2–3 options.
4. **Gemini** writes the step-by-step "how / when / where" narration in the chosen language, using *only* the itinerary JSON. It isn't allowed to change any facts.
5. **Fallback:** if Gemini can't be reached, the planner still works through the normal search fields, and the step text comes from templates in all three languages.

### 0.4 Gemini integration
- **Calls:** direct calls to the Gemini API through the `google_generative_ai` / REST client. The key pool is passed at build time with `--dart-define=GEMINI_KEYS=k1,k2,k3`, so keys are never committed to the repo.
- **Key pool:** move to the next key when a request fails with a 429 or 5xx (failover), and use exponential backoff.
- **Model:** a Flash-class model by default (fast, cheap, multimodal). The model name is a setting.
- **Caveats:**
  1. Keys inside a web bundle can be read by anyone who opens the site. Restrict each key to the hosting domain (HTTP referrer restriction) and **rotate the keys after the hackathon**.
  2. Spreading load across several free keys to get around quota may break Google's API terms. Use the pool for failover. The proper fix is to enable billing on one project (higher rate limits), and hackathon credits can usually pay for that.
- **After the hackathon:** move to **Firebase AI Logic** (`firebase_ai`) with App Check, so no keys ship in the app. Also look at the Gemini Live API for streaming two-way voice.

### 0.5 Hackathon feature cut (in build order)
| # | Feature | Demo version |
|---|---|---|
| 1 | Setup | Install Flutter, create the web project, theme, bundled data (metro stations with coordinates, ~30 bus routes, 5 auto hubs, ~80 places, station shops) |
| 2 | **Plan Your Trip** | Home map + "Where to?", option cards, detail screen with map polylines and steps, current GPS location |
| 3 | **One Ticket** | Fare breakdown, a fake UPI payment sheet, a **My Tickets** screen with Metro QR, PMPML e-ticket QR and auto seat card, plus an animated "live ticket" mark |
| 4 | **AI Assistant** | Floating button → language picker → chat + hold-to-talk mic (audio sent to Gemini) → reply read aloud (browser text-to-speech). Can start a trip plan and add stopovers |
| 5 | **Sign Translator** | Camera view. "Live" mode sends a frame to Gemini every ~4 s, and there's a tap-to-translate button. Translations show beside the original text, with Devanagari digits converted (११४ → 114) |
| 6 | **Stopovers** | "Add coffee / gift / food stop" → curated in-station shops + nearby places → "How long?" 10/15/20/30 min → trip re-planned |
| 7 | **Shared Auto** | Offered automatically when the destination is near a hub route. Seat booking + a simulated queue ("Auto MH12… boarding, 2/3 seats") |
| 8 | **Live buses + AI-detected alerts** | Simulated buses moving on the map with 🟢 crew-tracked / 🟡 inferred labels. Banners such as "⚠ AI-detected: Route X has not stopped at Y since 1 Dec" and "Frequency 15 → 30 min". A "Bus didn't stop" report button. A short "How it works" screen explains crew-phone tracking for the judges |

**Hero demo script:** Balewadi Phata → Panchshil Towers, Kharadi. Shows the walk to Balewadi Phata, the Pink Line to District Court, the change to Aqua, Ramwadi, then a shared auto or bus to Kharadi, with a coffee stop at District Court. The ticket is bought with one tap. The same request is then made by voice in Marathi, and a Marathi bus board is translated with the camera.

### 0.6 Do Google Cloud credits help?
- **Not needed for the demo.** The Gemini API free tier (AI Studio keys), Firebase Hosting (Spark), OSM tiles, OSRM and Nominatim are all free and need no billing.
- **Credits help if you:**
  - (a) enable billing on the Gemini API project for **much higher rate limits**. This is the single most useful thing for a live demo: 3–4 judges using the camera at once can use up the free-tier requests-per-minute limit.
  - (b) use **Vertex AI** Gemini, which is billed to the Cloud account.
  - (c) later add **Google Maps Platform**, Places for shop search, or **Cloud Run / Cloud Functions** (which need the Blaze plan).
- GDG hackathon credits are usually **Google Cloud promotional credits**. Check that they cover "Gemini API / Generative Language API" or Vertex AI for your billing account.

---

## 1. Research findings (as of Dec 2026)

### 1.1 Pune Metro network

All three lines meet at **District Court** (interchange).

| Line | Route | Status |
|---|---|---|
| **Purple (Line 1)** | PCMC ↔ Swargate | 13 stations open. Range Hills still under construction. Extensions to Nigdi (north) and Katraj (south) under construction |
| **Aqua (Line 2)** | Vanaz ↔ Ramwadi | 16 stations open. Extension to Wagholi via Viman Nagar and Kharadi Bypass under construction. Chandni Chowk extension also under construction |
| **Pink (Line 3)** | Maan (Hinjewadi) ↔ District Court | Opened 4 Nov 2026; Balewadi High Street and Balewadi Phata followed on 25 Nov. 19 of 23 stations open. Still to open: Baner Gaon, Baner Pashan Link Rd, Bhosale Nagar–RBI, Shivaji Nagar (2027) |

**Purple:** PCMC, Sant Tukaram Nagar, Nashik Phata, Kasarwadi, Phugewadi, Dapodi, Bopodi, Khadki, *(Range Hills – UC)*, Shivaji Nagar, District Court, Kasba Peth, Mahatma Phule Mandai, Swargate.

**Aqua:** Vanaz, Anand Nagar, Paud Phata, SNDT College, Garware College, Deccan Gymkhana, Chhatrapati Sambhaji Udyan, PMC, District Court, RTO, Pune Railway Station, Ruby Hall Clinic, Bund Garden, Yerwada, Kalyani Nagar, Ramwadi. *(The middle of this order still needs checking against the Maha Metro official list.)*

**Pink:** Maan, Maan–MIDC Circle Ph-II, Maan Bus Depot, Hinjawadi Ph-II Circle-II, Hinjawadi Ph-II Circle-I, Padmabhushan Chowk, Shivaji Maharaj Chowk Hinjawadi, Hinjawadi Ph-I, Wakad Chowk, Shiv Chhatrapati Sports Complex Mahalunge, Mitcon Balewadi, R K Laxman Museum Balewadi, Balewadi High Street, Balewadi Phata, *(Baner Gaon – UC)*, *(Baner Pashan Link Rd – UC)*, Aundh, Sakal Nagar, SPPU, *(Bhosale Nagar–RBI – UC)*, Agriculture College, *(Shivaji Nagar – UC)*, District Court.

Your example trip checks out against this network. **Balewadi Phata (Pink) → District Court (change to Aqua) → Ramwadi → bus or shared auto → Panchshil Towers, Kharadi.**

### 1.2 PMPML bus data

- **No official GTFS feed and no public live-tracking API.** PMPML sends live data only to its own *Aapli PMPML* app and to Google Maps through a 2022 Google Cloud deal. Neither is open to developers.
- **Open data that exists:** stop locations (KML, public domain, last updated Jan 2024, OpenCity / Pune Open Data portal) and older route lists and timetables. Datameet-Pune began a community GTFS project but never finished it (wiki last updated 2017).
- PMPML runs about 370 routes, plus about 117 Rainbow BRT routes. Moovit reports about 549 routes and 8,300 stops.
- **What this means for us:** we will build and clean our own bus dataset. For live positions, the crew-phone tracking system you proposed is the only option, so it becomes central to the product rather than an extra.

### 1.3 Metro ticketing

- Pune Metro QR tickets are sold through **ONDC**: Paytm since Apr 2026, and Uber. They are also sold through the official Pune Metro app, WhatsApp and the NCMC "One Pune" card.
- **What this means for us:** to issue real metro QR tickets, PunekarPass would have to register as an **ONDC buyer app**. For PMPML e-tickets we would need a direct agreement with PMPML. Until then, the prototype issues **simulated tickets** (see §5.2).

---

## 2. Product scope

| # | Feature | Who uses it |
|---|---|---|
| F1 | **Plan Your Trip**: multimodal route with step-by-step directions, map, ETA, distance and fare | Commuter |
| F2 | **One Ticket**: a single fare and a single payment produce both a Metro QR and a PMPML e-ticket (plus a shared-auto seat if chosen) | Commuter |
| F3 | **Stopovers**: "I want coffee / a gift" on the way. Shows shops inside stations and near the route, asks how long you'll stay, and re-plans the trip | Commuter |
| F4 | **AI Assistant**: floating button at the bottom right. Chat or voice in Marathi, Hindi, Gujarati, Tamil, Telugu and more. Can plan trips and answer questions | Commuter |
| F5 | **Sign Translator**: point the camera at a bus board or station sign to get a live translation (e.g. Devanagari "११४ – हडपसर" → "114 – Hadapsar") | Commuter |
| F6 | **Shared Auto (last mile)**: fixed-route shared autos from 5 hubs to office clusters, with a queue and seat booking | Commuter, Auto partner, Ops |
| F7 | **Crew Tracking**: driver and conductor phones become the bus GPS. Trips start and end with a QR scan | Driver, Conductor |
| F8 | **Live Bus Map**: real positions and ETAs, with a "Bus didn't stop" report button | Commuter |
| F9 | **AI Service Intelligence**: detects stops that are no longer served, changes in frequency, and route diversions, then updates the app automatically | Ops, Commuter |
| F10 | **Ops Dashboard** (web): fleet map, anomaly review, auto queue and partner management, lottery for selecting official drivers | PMPML / Metro ops |

---

## 3. System architecture (long-term; see §0 for the hackathon version)

```
┌────────────────────── Flutter monorepo (melos) ──────────────────────┐
│ apps/commuter      Android · iOS · Web    F1–F6, F8                  │
│ apps/partner       Android                Crew mode (F7) + Auto mode (F6) │
│ apps/ops           Web                    F9 review, F10             │
│ packages/core      models, API client, theme ("Metro" design system),│
│                    l10n, map widgets, shared UI                       │
└───────────────────────────────┬──────────────────────────────────────┘
                                │ HTTPS / WebSocket (realtime)
┌───────────────────────────────▼──────────────────────────────────────┐
│ Backend (recommended: Supabase)                                       │
│  • Postgres + PostGIS: stops, routes, trips, GPS pings, tickets       │
│  • Auth: phone OTP (commuters), employee ID (crew), partner ID        │
│  • Realtime: live bus positions, auto queue                           │
│  • Edge Functions: tickets (signed QR), payments webhook, AI proxy    │
├───────────────────────────────────────────────────────────────────────┤
│ Routing service: OpenTripPlanner 2 (GTFS metro + GTFS bus + shared-   │
│   auto "flex" legs + OSM Pune for walking). Phase 1 can use a simpler │
│   in-house router; same API contract either way                       │
│ Intelligence service (Python): GPS → dwell/headway → anomaly jobs     │
│ AI: Claude (chat + tool use + vision) via the backend proxy; API keys │
│   never ship in the app                                               │
│ Maps: flutter_map + OSM vector/raster tiles (MapTiler/Stadia)         │
│ Places: hand-curated in-station shops + Google Places / OSM Overpass  │
│   for shops outside stations                                          │
│ Payments: Razorpay (UPI) test mode                                    │
└───────────────────────────────────────────────────────────────────────┘
```

**Main Flutter packages:** `flutter_map`, `geolocator`, `go_router`, `riverpod`, `dio`, `supabase_flutter`, `qr_flutter`, `mobile_scanner`, `camera`, `google_mlkit_text_recognition`, `google_mlkit_translation`, `speech_to_text`, `flutter_tts`, `flutter_background_service` (crew tracking), `intl`/ARB for l10n, `razorpay_flutter`.

---

## 4. Data plan

| Dataset | Source | Approach |
|---|---|---|
| Metro stations, lines, coordinates | Wikipedia / Maha Metro + OSM | Write a GTFS feed by hand: 3 lines, open stations only, with an `opens_on` flag for stations under construction |
| Metro timetable and fares | Maha Metro published timings and fare slabs | `frequencies.txt` by time band (e.g. every 7–10 min at peak). Fare matrix by distance slab *(check current fares)* |
| Bus stops | Pune Open Data KML (public domain) | Import into PostGIS, remove duplicate names, add Marathi and English names |
| Bus routes and stop sequences | Pune Open Data route lists + manual curation | **MVP: about 30 routes** covering the 5 auto hubs and main metro feeders. Grow the list over time |
| Bus timetable | Published schedule → later replaced by **observed** data from F7/F9 | Starts as a static estimate. AI updates it from real GPS data |
| Station shops (F3) | No public data | Hand-curate a demo set. Later, an ops screen lets Maha Metro manage its station tenants |
| Shared-auto routes (F6) | We define them | Fixed polylines, drop points and fares per hub |
| Offices (auto destinations) | OSM + curation | E.g. EON IT Park, WTC, Panchshil Tech Park / Towers (Kharadi); Hinjewadi Ph 1/2/3 |

**Demo mode:** a **bus simulator** moves buses along routes with realistic headways and some "skipped stops". This lets us demonstrate the live map and the AI detection before real crews use the app.

---

## 5. Feature design

### F1 — Plan Your Trip
- **Input:** source (current location, search, or a pin on the map), destination, depart now / leave at / arrive by. Preferences: fastest, fewest changes, least walking, cheapest. Option to include shared autos.
- **Output:** 2–4 itinerary cards showing total time, walking distance, fare, number of changes, and a coloured leg strip (🚶 → 🟪/🩷/🟦 metro → 🚌 → 🛺 → 🚶).
- **Detail screen:** full route on the map plus a step list with the **how / when / where / what** for every leg:
  - *Walk 400 m (5 min) to Balewadi Phata Metro, Gate 2.* Turn-by-turn walking directions.
  - *Board the Pink Line towards District Court, platform 1. Next trains 09:12, 09:20. Ride 11 stops (≈24 min).*
  - *At District Court, change to the Aqua Line towards Ramwadi. Follow the signs to Level −1 (≈4 min walk).*
  - *Get off at Ramwadi. Take Exit B.*
  - *Walk 150 m to the "Ramwadi Jakat Naka" stop. Bus 1xx at 10:02 (live 🟢 2 min late). Get off at "Kharadi Bypass – EON" (6 stops).* — or *Shared auto from the Ramwadi hub, ₹xx, leaves when full (~3 min)*
  - *Walk 220 m to Panchshil Towers.*
- **Live trip mode:** follows your position, reminds you when your stop is coming up ("Get off at the next station"), and re-routes if you miss a connection.

### F2 — One Ticket
- On the itinerary there is a **"Buy all tickets – ₹NN"** button. It shows the fare breakdown (Metro ₹x + PMPML ₹y + Auto ₹z) and takes one UPI payment.
- **"My Tickets"** shows the tickets for that trip on one screen, as swipeable cards:
  - **Metro QR**: a signed token, valid for entry and exit, with entry/exit status shown.
  - **PMPML e-ticket**: route, from and to stops, fare, validity, plus a QR for the conductor to scan in the partner app and an animated "live" mark that makes screenshots easy to spot.
  - **Shared-auto seat**: hub, queue number, auto number once assigned.
- **Prototype:** tickets are JWTs signed by our backend. The partner app (conductor) and a test "gate scanner" screen check them. Payments use Razorpay test mode.
- **Production path:** use ONDC for Metro and a PMPML API for buses. The ticketing code sits behind a `TicketProvider` interface so the real provider can replace the simulated one.

### F3 — Stopovers
- Entry points: an "Add a stop" chip on the itinerary, or ask the assistant ("I also want coffee").
- **Category → where to look:** we search shops inside the stations on the route (curated data) and shops near the walking or bus parts of the route (Places search within a buffer around the route).
- **Results:** "Café Coffee Day at District Court (concourse level) · 0 min detour" or "Starbucks near Ramwadi, 300 m off route".
- **Dwell prompt:** "How long will you stay? 10 / 15 / 20 / 30 min / custom". The trip is re-planned with a hold at that point. The ticket question is handled too: Metro allows a set time between entry and exit, and the app warns if the stop would go past it.

### F4 — AI Assistant
- A floating button at the bottom right opens a chat sheet with a 🎤 hold-to-talk button and 🔊 voice replies.
- **Language:** see question Q6. Recommended: choose the language once during onboarding (stored in settings). The assistant can also switch language when asked ("मराठीत बोला") or when it detects a different language.
- **Speech:** on-device speech-to-text (`speech_to_text`, locales mr-IN, hi-IN, gu-IN, ta-IN, te-IN, kn-IN, bn-IN, en-IN) and on-device `flutter_tts`. Optional upgrade: Bhashini (the Government of India's language AI) for better speech recognition in Indian languages.
- **Brain:** Claude via the backend proxy, with tools: `plan_trip`, `search_place`, `get_live_bus`, `find_shops_on_route`, `get_fare`, `book_tickets` (always asks you to confirm). This way, "Mala Balewadi Phata varun Panchshil Towers la jaycha aahe" returns a real itinerary card with steps in Marathi.

### F5 — Sign Translator
- A full-screen camera view. Recognised text gets **translated labels drawn over the frame, next to the original text**.
- **Android/iOS:** ML Kit text recognition (supports Devanagari) and ML Kit on-device translation (Marathi, Hindi, Gujarati, Tamil, Telugu, Kannada, Bengali, English). Works offline and in real time at about 2–3 fps.
- **Web:** take a still photo, then Claude vision does OCR and translation.
- **Transit-specific help:** Devanagari digits become Latin digits (११४ → 114). If a route number is found, a tap opens that route's live info. Place names are transliterated rather than translated literally.

### F6 — Shared Auto (last mile)
- **Hubs** (❓Q8 — Kharadi and Hadapsar have **no open metro station** yet):

  | Corridor | Proposed hub |
  |---|---|
  | Hinjewadi | Hinjawadi Ph-I metro (Pink) |
  | Baner–Balewadi | Balewadi High Street metro (Pink) |
  | Yerawada–Kalyani Nagar | Kalyani Nagar metro (Aqua) |
  | Kharadi | Ramwadi metro (Aqua), nearest open station |
  | Hadapsar | Hadapsar Gadital PMPML hub (no metro yet) |

- Each hub has 2–4 **fixed routes** with named drop points (office gates). A fixed fare per seat.
- **Commuter flow:** if the trip ends near a route's drop point, the planner offers 🛺 as a choice. You book a seat (inside One Ticket), then see your queue position and boarding bay, then get "Auto MH12-AB-1234 is boarding" → drop → done.
- **Partner (auto) flow:** check in at the hub queue, see the passengers assigned to you, then start the trip. The auto **leaves when full (3) or after T minutes with at least 2 passengers**. You confirm each drop and get back in the queue automatically.
- **Ops:** list of official drivers per hub, **lottery selection** (random draw with a seed that can be audited), trip and earnings report (paid per trip with at least 2 passengers).

### F7 — Crew Tracking
- **Partner app, crew mode:** log in with employee ID, then scan the **QR sticker on the bus** (it encodes the bus registration). Choose the route and direction, or pick from today's duty, then **Start trip**.
- A foreground service sends GPS every 5–10 s. It **buffers pings while offline** and uploads them when the connection returns. Battery-aware: it sends less often while the bus is stopped.
- **Driver and conductor phones together:** both phones link to the same trip, and the backend merges them (best accuracy / most recent). If one phone drops out, the other keeps the bus visible.
- **Forgot to scan:** with consent, during duty hours only (e.g. 10:00–18:00, configurable), the backend matches the phone's movement to a route and **opens an "inferred trip"** marked with lower confidence. A forgotten end scan is closed automatically at the terminus or after a period of no movement.
- **Privacy:** tracking only during duty hours, a visible notification, consent recorded as required by India's DPDP Act, and data kept for a limited time.

### F8 — Live Bus Map
- Bus markers with route numbers, a confidence label (🟢 tracked / 🟡 inferred / ⚪ scheduled only), and ETA to your stop.
- **"Bus didn't stop" and "Bus is crowded"** reports, which F9 uses as extra evidence.

### F9 — AI Service Intelligence

| Detector | Signal | Method (v1 → v2) |
|---|---|---|
| **Stop no longer served** | Dwell events per stop and route (speed < 3 km/h within 30 m for 10 s or more) + commuter "didn't stop" reports | Dwell rate over the last N trips compared with the historical baseline, with a minimum sample size → v2: Bayesian change-point detection |
| **Frequency changed** | Observed headways by route, direction and time band | Rolling median compared with the published schedule plus CUSUM change detection: "15 → 30 min since 2 Dec" |
| **Route diversion / new stop** | Traces that leave the route polyline; new clusters of dwell points | Map-matching + DBSCAN clustering |
| **ETA** | Segment travel times by time of day | v1: historical averages + live offset → v2: gradient-boosted model |

- **Output:** a `ServiceChange` record (type, route, stop, confidence, evidence). It is published to the app according to the policy chosen in ❓Q9, shows up as a banner ("⚠ Route 114 has not stopped at X since 1 Dec, AI-detected"), and **updates the router's data** so trip plans stop using that stop.

### F10 — Ops Dashboard (Flutter web)
Fleet map, anomaly review queue (approve, reject or edit), schedule editor, auto hubs and queues, partner list and lottery, ticket and validation statistics.

---

## 6. UI / theme

- **"Metro" design system:** based on Pune Metro's look (clean white surfaces, a deep transit-blue primary colour) with the **line colours as accents**: Purple, Aqua and Pink for metro legs, PMPML red/orange for bus legs, auto yellow-green for shared autos. Large tap targets and high contrast. Fonts with Devanagari and other Indic scripts (Noto Sans family, Mukta). Dark mode.
- **Branding:** our own name and logo, "PunekarPass". We will not use Maha Metro or PMPML logos, because this is not an official app until a partnership exists.
- **Main screens (commuter):** Onboarding & language → Home (map + "Where to?" card + saved places) → Search → Itinerary options → Itinerary detail / live trip → Add stopover → Checkout → My Tickets → Live bus map → Sign translator → Assistant sheet (on every screen) → Profile / settings.

---

## 7. Delivery phases (after the hackathon)

| Phase | Deliverable |
|---|---|
| **0. Foundation** | Install Flutter SDK, monorepo, CI, design system, l10n scaffold, backend project, metro GTFS + bus seed data imported |
| **1. Plan Your Trip** | Map, search, router, itinerary list and detail with step-by-step directions, live trip mode (metro + bus + walk) |
| **2. One Ticket** | Combined checkout, test payments, signed Metro and PMPML tickets, My Tickets, conductor/gate validator |
| **3. Stopovers** | Curated station shops + Places search, dwell prompt, re-plan |
| **4. AI Assistant** | Chat, tool use, voice in/out, multiple languages |
| **5. Sign Translator** | Live camera OCR + translation (mobile), photo + vision (web) |
| **6. Shared Auto** | Hubs, routes, booking, queue, partner auto mode, ops management + lottery |
| **7. Crew Tracking & Live Map** | Partner crew mode, merging both phones, inferred trips, simulator, live map + reports |
| **8. Service Intelligence + Ops** | Detectors, ServiceChange pipeline, banners, router updates, ops dashboard |

Each phase ends with a demo build that runs on Android, iOS and Web (camera features are limited on Web, and crew tracking is Android-only).

---

## 8. Risks & assumptions

- **Official integrations (ONDC, PMPML ticketing, PMPML GPS) are out of our control.** Everything is built behind interfaces with simulated implementations.
- **Bus data quality:** the open data is old (2024 stops, older routes). This is exactly what F7/F9 fix over time, and we start with a curated subset.
- **Speech recognition quality** for Indian languages varies by device and browser. Bhashini is the fallback.
- **Background location** policies: Google Play and iOS both need clear disclosure. The crew app targets Android with a foreground service.
- **Station status changes quickly** (Pink Line stations are still opening), so the station data has open dates in it.

---

## 9. Sources
- [List of Pune Metro stations (Wikipedia)](https://en.wikipedia.org/wiki/List_of_Pune_Metro_stations), [Pink Line](https://en.wikipedia.org/wiki/Pink_Line_(Pune_Metro)), [Aqua Line](https://en.wikipedia.org/wiki/Aqua_Line_(Pune_Metro)), [Purple Line](https://en.wikipedia.org/wiki/Purple_Line_(Pune_Metro))
- [Pune Metro Line 3 guide (Hexahome)](https://www.hexahome.in/blog/guides/pune-metro-line-3-hinjewadi-shivajinagar/)
- [Pune PMPML Bus Stops Map (OpenCity)](https://data.opencity.in/dataset/pune-bus-stops-and-routes/resource/pune-pmpml-bus-stops-map), [Datameet-Pune GTFS project](https://github.com/datameet-pune/datameet-pune.github.io/wiki/Project%3A-GTFS-feed-creation)
- [PMPML × Google Cloud live tracking](https://www.googlecloudpresscorner.com/2022-11-01-PMPML-and-Google-Cloud-Join-Hands-to-Build-an-Intelligent-Transit-Management-System-for-Live-Tracking-of-Buses), [Aapli PMPML app](https://www.thebridgechronicle.com/news/aapli-pmpml-app-to-offer-live-bus-tracking-for-entire-fleet-soon)
- [Paytm × Maha Metro × ONDC QR ticketing](https://paytm.com/blog/payments/qr-code/paytm-maha-metro-ondc-qr-ticketing-pune-nagpur-metro-travel/), [Uber Pune Metro tickets](https://www.punekarnews.in/?p=235810), [Line 3 ticketing options](https://www.punekarnews.in/?p=248468)
