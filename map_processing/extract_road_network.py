"""
Offline GPS – Road Network Extractor v2
Queries the local Valhalla service (http://localhost:8002) to build a dense,
real-road graph for Central India covering all major cities, towns, and
arterial roads that fall within the MBTiles coverage area.

Run after starting the valhalla-service Docker container:
    docker start valhalla-service
    cd "D:\Offline gps\Offline-maps"
    venv\Scripts\python map_processing\extract_road_network.py
"""

import requests
import json
import os
import sys

VALHALLA_URL = "http://localhost:8002/route"
OUTPUT_PATH = "assets/routing/road_network.json"

# ---------------------------------------------------------------------------
# 1. Node catalogue  (id, name, lat, lon)
# ---------------------------------------------------------------------------
# ~200 nodes covering:
#   • Major cities: Bhopal, Indore, Jabalpur, Gwalior, Ujjain, Raipur, etc.
#   • Regional highway junctions
#   • Bhopal urban grid (all key squares, stations, colonies)
#   • Inter-city corridor waypoints
# ---------------------------------------------------------------------------
NODES = [
    # ── MAJOR CITIES ────────────────────────────────────────────────────────
    {"id": "bhopal",        "name": "Bhopal",                   "lat": 23.2599, "lon": 77.4126},
    {"id": "indore",        "name": "Indore",                   "lat": 22.7196, "lon": 75.8577},
    {"id": "jabalpur",      "name": "Jabalpur",                 "lat": 23.1815, "lon": 79.9864},
    {"id": "gwalior",       "name": "Gwalior",                  "lat": 26.2183, "lon": 78.1828},
    {"id": "ujjain",        "name": "Ujjain",                   "lat": 23.1765, "lon": 75.7885},
    {"id": "sagar",         "name": "Sagar",                    "lat": 23.8388, "lon": 78.7378},
    {"id": "rewa",          "name": "Rewa",                     "lat": 24.5362, "lon": 81.2967},
    {"id": "satna",         "name": "Satna",                    "lat": 24.5775, "lon": 80.8322},
    {"id": "ratlam",        "name": "Ratlam",                   "lat": 23.3315, "lon": 75.0367},
    {"id": "khandwa",       "name": "Khandwa",                  "lat": 21.8266, "lon": 76.3505},
    {"id": "chhindwara",    "name": "Chhindwara",               "lat": 22.0575, "lon": 78.9348},
    {"id": "betul",         "name": "Betul",                    "lat": 21.9100, "lon": 77.9000},
    {"id": "hoshangabad",   "name": "Hoshangabad (Narmadapuram)","lat": 22.7519, "lon": 77.7289},
    {"id": "itarsi",        "name": "Itarsi",                   "lat": 22.6136, "lon": 77.7647},
    {"id": "narsinghpur",   "name": "Narsinghpur",              "lat": 22.9450, "lon": 79.1942},
    {"id": "damoh",         "name": "Damoh",                    "lat": 23.8333, "lon": 79.4333},
    {"id": "tikamgarh",     "name": "Tikamgarh",                "lat": 24.7430, "lon": 78.8321},
    {"id": "chhatarpur",    "name": "Chhatarpur",               "lat": 24.9170, "lon": 79.5940},
    {"id": "panna",         "name": "Panna",                    "lat": 24.7210, "lon": 80.1860},
    {"id": "katni",         "name": "Katni",                    "lat": 23.8333, "lon": 80.4000},
    {"id": "seoni",         "name": "Seoni",                    "lat": 22.0860, "lon": 79.5390},
    {"id": "mandla",        "name": "Mandla",                   "lat": 22.5985, "lon": 80.3787},
    {"id": "dindori",       "name": "Dindori",                  "lat": 22.9490, "lon": 81.0790},
    {"id": "shahdol",       "name": "Shahdol",                  "lat": 23.2960, "lon": 81.3580},
    {"id": "anuppur",       "name": "Anuppur",                  "lat": 23.1000, "lon": 81.6900},
    {"id": "singrauli",     "name": "Singrauli",                "lat": 24.1991, "lon": 82.6710},
    {"id": "sidhi",         "name": "Sidhi",                    "lat": 24.4157, "lon": 81.8800},
    {"id": "neemuch",       "name": "Neemuch",                  "lat": 24.4740, "lon": 74.8690},
    {"id": "mandsaur",      "name": "Mandsaur",                 "lat": 24.0730, "lon": 75.0700},
    {"id": "shivpuri",      "name": "Shivpuri",                 "lat": 25.4260, "lon": 77.6590},
    {"id": "guna",          "name": "Guna",                     "lat": 24.6476, "lon": 77.3134},
    {"id": "ashoknagar",    "name": "Ashoknagar",               "lat": 24.5760, "lon": 77.7310},
    {"id": "datia",         "name": "Datia",                    "lat": 25.6650, "lon": 78.4660},
    {"id": "bhind",         "name": "Bhind",                    "lat": 26.5630, "lon": 78.7850},
    {"id": "morena",        "name": "Morena",                   "lat": 26.4985, "lon": 77.9995},
    {"id": "sheopur",       "name": "Sheopur",                  "lat": 25.6690, "lon": 76.6978},
    {"id": "khargone",      "name": "Khargone",                 "lat": 21.8230, "lon": 75.6174},
    {"id": "barwani",       "name": "Barwani",                  "lat": 22.0329, "lon": 74.9009},
    {"id": "dhar",          "name": "Dhar",                     "lat": 22.5985, "lon": 75.2985},
    {"id": "jhabua",        "name": "Jhabua",                   "lat": 22.7670, "lon": 74.5930},
    {"id": "alirajpur",     "name": "Alirajpur",                "lat": 22.3094, "lon": 74.3620},
    {"id": "harda",         "name": "Harda",                    "lat": 22.3391, "lon": 77.0894},
    {"id": "balaghat",      "name": "Balaghat",                 "lat": 21.8095, "lon": 80.1850},
    {"id": "niwari",        "name": "Niwari",                   "lat": 25.0000, "lon": 78.6000},

    # ── REGIONAL HIGHWAY JUNCTION WAYPOINTS ─────────────────────────────────
    {"id": "dewas",         "name": "Dewas",                    "lat": 22.9676, "lon": 76.0534},
    {"id": "mhow",          "name": "Mhow",                     "lat": 22.5500, "lon": 75.7600},
    {"id": "pithampur",     "name": "Pithampur Industrial",     "lat": 22.6025, "lon": 75.6916},
    {"id": "sehore",        "name": "Sehore",                   "lat": 23.2032, "lon": 77.0844},
    {"id": "ashta",         "name": "Ashta",                    "lat": 23.0210, "lon": 76.7210},
    {"id": "vidisha",       "name": "Vidisha",                  "lat": 23.5251, "lon": 77.8081},
    {"id": "raisen",        "name": "Raisen",                   "lat": 23.3323, "lon": 77.7818},
    {"id": "mandideep",     "name": "Mandideep",                "lat": 23.0645, "lon": 77.5186},
    {"id": "obaidullaganj", "name": "Obaidullaganj",            "lat": 22.9818, "lon": 77.6253},
    {"id": "narsimhapur_jn","name": "Narsinghpur Jn",          "lat": 22.9450, "lon": 79.1942},
    {"id": "pipariya",      "name": "Pipariya",                 "lat": 22.7667, "lon": 78.3500},
    {"id": "gadarwara",     "name": "Gadarwara",                "lat": 22.9200, "lon": 78.7900},
    {"id": "sihora",        "name": "Sihora",                   "lat": 23.4870, "lon": 80.1050},
    {"id": "maihar",        "name": "Maihar",                   "lat": 24.2630, "lon": 80.7560},
    {"id": "birsinghpur",   "name": "Birsinghpur",              "lat": 23.8900, "lon": 81.0010},
    {"id": "umariya",       "name": "Umariya",                  "lat": 23.5340, "lon": 80.8360},
    {"id": "khurai",        "name": "Khurai",                   "lat": 24.0530, "lon": 78.3310},
    {"id": "bina",          "name": "Bina Etawa",               "lat": 24.1710, "lon": 78.1340},
    {"id": "lalitpur",      "name": "Lalitpur (MP/UP border)", "lat": 24.6889, "lon": 78.4149},
    {"id": "lahar",         "name": "Lahar",                    "lat": 26.1900, "lon": 78.9400},
    {"id": "dabra",         "name": "Dabra",                    "lat": 25.8880, "lon": 78.3310},
    {"id": "pichhore",      "name": "Pichhore",                 "lat": 25.5570, "lon": 77.8730},
    {"id": "raghogarh",     "name": "Raghogarh",                "lat": 24.4040, "lon": 77.1950},
    {"id": "mungaoli",      "name": "Mungaoli",                 "lat": 24.4070, "lon": 77.5570},
    {"id": "basoda",        "name": "Basoda",                   "lat": 23.8530, "lon": 77.9270},
    {"id": "kurwai",        "name": "Kurwai",                   "lat": 24.1020, "lon": 77.9440},
    {"id": "nateran",       "name": "Nateran",                  "lat": 23.6960, "lon": 77.9120},
    {"id": "sanchi",        "name": "Sanchi",                   "lat": 23.4820, "lon": 77.7390},
    {"id": "begamganj",     "name": "Begamganj",                "lat": 23.5940, "lon": 77.9900},
    {"id": "bhopal_bypass_e","name": "Bhopal Bypass East",     "lat": 23.2000, "lon": 77.5200},

    # ── BHOPAL URBAN GRID ───────────────────────────────────────────────────
    {"id": "bhopal_station","name": "Bhopal Central Station",  "lat": 23.2672, "lon": 77.4130},
    {"id": "nadra_bus",     "name": "Nadra Bus Stand",          "lat": 23.2645, "lon": 77.4105},
    {"id": "royal_market",  "name": "Royal Market / Peer Gate","lat": 23.2580, "lon": 77.3995},
    {"id": "vip_road",      "name": "VIP Road / Upper Lake",   "lat": 23.2680, "lon": 77.3820},
    {"id": "lalghati",      "name": "Lalghati Square",          "lat": 23.2780, "lon": 77.3620},
    {"id": "bairagarh",     "name": "Bairagarh",                "lat": 23.2738, "lon": 77.3337},
    {"id": "airport",       "name": "Raja Bhoj Airport",        "lat": 23.2875, "lon": 77.3378},
    {"id": "gandhi_nagar",  "name": "Gandhi Nagar",             "lat": 23.2980, "lon": 77.3450},
    {"id": "kamla_park",    "name": "Kamla Park / Retghat",    "lat": 23.2490, "lon": 77.3980},
    {"id": "polytechnic",   "name": "Polytechnic Square",       "lat": 23.2425, "lon": 77.3985},
    {"id": "roshanpura",    "name": "Roshanpura Square",        "lat": 23.2410, "lon": 77.4005},
    {"id": "new_market",    "name": "New Market",               "lat": 23.2341, "lon": 77.4018},
    {"id": "tt_nagar",      "name": "TT Nagar",                 "lat": 23.2333, "lon": 77.3960},
    {"id": "mata_mandir",   "name": "Mata Mandir Square",       "lat": 23.2260, "lon": 77.4020},
    {"id": "manit",         "name": "MANIT Bhopal",             "lat": 23.2160, "lon": 77.4070},
    {"id": "shivaji_nagar", "name": "Shivaji Nagar",            "lat": 23.2320, "lon": 77.4200},
    {"id": "stop_12",       "name": "12 No. Stop / Arera Colony","lat": 23.2250, "lon": 77.4250},
    {"id": "mp_nagar",      "name": "MP Nagar Zone 1",          "lat": 23.2332, "lon": 77.4343},
    {"id": "mp_nagar_zone2","name": "MP Nagar Zone 2",          "lat": 23.2350, "lon": 77.4380},
    {"id": "chetak_bridge", "name": "Chetak Bridge",            "lat": 23.2410, "lon": 77.4420},
    {"id": "isbt",          "name": "ISBT Bhopal",              "lat": 23.2382, "lon": 77.4485},
    {"id": "govindpura",    "name": "Govindpura",               "lat": 23.2480, "lon": 77.4560},
    {"id": "bhel_jubilee",  "name": "BHEL Jubilee Gate",        "lat": 23.2450, "lon": 77.4750},
    {"id": "piplani",       "name": "Piplani Square",           "lat": 23.2520, "lon": 77.4850},
    {"id": "ayodhya_bypass","name": "Ayodhya Bypass",           "lat": 23.2866, "lon": 77.4314},
    {"id": "bhanpur",       "name": "Bhanpur",                  "lat": 23.2950, "lon": 77.4200},
    {"id": "rkmp_station",  "name": "Rani Kamlapati Station",   "lat": 23.2186, "lon": 77.4377},
    {"id": "arera_colony",  "name": "Arera Colony",             "lat": 23.2112, "lon": 77.4329},
    {"id": "bittan_market", "name": "Bittan Market",            "lat": 23.2150, "lon": 77.4280},
    {"id": "shahpura",      "name": "Shahpura Lake",            "lat": 23.2000, "lon": 77.4167},
    {"id": "kolar_road",    "name": "Kolar Road",               "lat": 23.1829, "lon": 77.4177},
    {"id": "danish_kunj",   "name": "Danish Kunj",              "lat": 23.1650, "lon": 77.4150},
    {"id": "misrod",        "name": "Misrod / Aashima Mall",    "lat": 23.1608, "lon": 77.4683},
    {"id": "bagsewaniya",   "name": "Bagsewaniya / AIIMS",      "lat": 23.1900, "lon": 77.4550},
    {"id": "samardha",      "name": "11 Mile Samardha",         "lat": 23.1350, "lon": 77.4950},
    {"id": "berasia",       "name": "Berasia",                  "lat": 23.6318, "lon": 77.4414},
    {"id": "suraj_nagar",   "name": "Suraj Nagar",              "lat": 23.3100, "lon": 77.4300},
    {"id": "khajuri_bypass","name": "Khajuri Bypass",           "lat": 23.3330, "lon": 77.4600},
    {"id": "neelbad",       "name": "Neelbad",                  "lat": 23.1430, "lon": 77.5200},
    {"id": "ratibad",       "name": "Ratibad",                  "lat": 23.1150, "lon": 77.5500},
    {"id": "bhopal_north",  "name": "Bhopal North / Karond",    "lat": 23.3100, "lon": 77.4000},
    {"id": "chhola_mandir", "name": "Chhola Mandir",            "lat": 23.2820, "lon": 77.4500},
    {"id": "habibganj_jn",  "name": "Habibganj Junction",       "lat": 23.2300, "lon": 77.4350},
    {"id": "nehru_nagar",   "name": "Nehru Nagar",              "lat": 23.2050, "lon": 77.4450},

    # ── INDORE URBAN ────────────────────────────────────────────────────────
    {"id": "indore_station","name": "Indore Railway Station",   "lat": 22.7227, "lon": 75.8676},
    {"id": "rajwada",       "name": "Rajwada / Sarafa",         "lat": 22.7180, "lon": 75.8560},
    {"id": "vijay_nagar",   "name": "Vijay Nagar",              "lat": 22.7515, "lon": 75.9009},
    {"id": "super_corridor","name": "Super Corridor",           "lat": 22.7980, "lon": 75.9450},
    {"id": "palasia",       "name": "Palasia Square",           "lat": 22.7238, "lon": 75.8820},
    {"id": "chhoti_gwaltoli","name": "Chhoti Gwaltoli",         "lat": 22.7196, "lon": 75.8683},
    {"id": "lasudia",       "name": "Lasudia Mori",             "lat": 22.7700, "lon": 75.9100},
    {"id": "bypass_indore", "name": "Indore Bypass",            "lat": 22.7000, "lon": 75.8700},

    # ── JABALPUR URBAN ──────────────────────────────────────────────────────
    {"id": "jabalpur_station","name": "Jabalpur Station",        "lat": 23.1696, "lon": 79.9450},
    {"id": "madan_mahal",   "name": "Madan Mahal",              "lat": 23.1620, "lon": 79.9370},
    {"id": "vijay_nagar_jbp","name": "Vijay Nagar Jabalpur",    "lat": 23.1950, "lon": 79.9850},
    {"id": "adhartal",      "name": "Adhartal / Narmada Hospital","lat": 23.1820, "lon": 79.9700},

    # ── GWALIOR URBAN ───────────────────────────────────────────────────────
    {"id": "gwalior_station","name": "Gwalior Station",          "lat": 26.2117, "lon": 78.1760},
    {"id": "lashkar",       "name": "Lashkar / City Center",    "lat": 26.2241, "lon": 78.1876},
    {"id": "morar",         "name": "Morar",                    "lat": 26.2200, "lon": 78.2300},
    {"id": "thatipur",      "name": "Thatipur",                 "lat": 26.2400, "lon": 78.1700},

    # ── UJJAIN URBAN ────────────────────────────────────────────────────────
    {"id": "ujjain_station","name": "Ujjain Station",           "lat": 23.1813, "lon": 75.7836},
    {"id": "mahakaleshwar", "name": "Mahakaleshwar Temple",     "lat": 23.1826, "lon": 75.7679},
    {"id": "freeganj",      "name": "Freeganj / Kothi",         "lat": 23.1770, "lon": 75.7730},
]

# ---------------------------------------------------------------------------
# 2. Edge pairs (bidirectional queries)
# ---------------------------------------------------------------------------
EDGE_PAIRS = [
    # ── NATIONAL HIGHWAYS (NH) ──────────────────────────────────────────────
    # NH46 / NH46A: Bhopal – Indore corridor via Sehore / Ashta / Dewas
    ("bhopal",          "sehore"),
    ("sehore",          "ashta"),
    ("ashta",           "dewas"),
    ("dewas",           "indore"),
    ("dewas",           "ujjain"),
    ("indore",          "mhow"),
    ("indore",          "pithampur"),
    ("indore",          "dhar"),
    ("dhar",            "khargone"),
    ("khargone",        "barwani"),
    ("barwani",         "alirajpur"),
    ("dhar",            "jhabua"),
    ("indore",          "ratlam"),
    ("ratlam",          "neemuch"),
    ("neemuch",         "mandsaur"),
    ("ratlam",          "ujjain"),

    # NH86 / NH46: Bhopal – Jabalpur corridor
    ("bhopal",          "mandideep"),
    ("mandideep",       "obaidullaganj"),
    ("obaidullaganj",   "hoshangabad"),
    ("hoshangabad",     "itarsi"),
    ("itarsi",          "pipariya"),
    ("pipariya",        "gadarwara"),
    ("gadarwara",       "narsinghpur"),
    ("narsinghpur",     "jabalpur"),
    ("jabalpur",        "seoni"),
    ("jabalpur",        "katni"),
    ("katni",           "damoh"),
    ("damoh",           "sagar"),

    # NH39: Bhopal – Sagar – Chhatarpur
    ("bhopal",          "vidisha"),
    ("vidisha",         "sanchi"),
    ("vidisha",         "raisen"),
    ("raisen",          "sagar"),
    ("sagar",           "damoh"),
    ("sagar",           "chhatarpur"),
    ("chhatarpur",      "panna"),
    ("panna",           "satna"),
    ("satna",           "rewa"),
    ("rewa",            "singrauli"),
    ("rewa",            "sidhi"),
    ("chhatarpur",      "tikamgarh"),
    ("tikamgarh",       "niwari"),
    ("tikamgarh",       "lalitpur"),

    # NH27: Itarsi – Nagpur corridor via Betul
    ("itarsi",          "betul"),
    ("betul",           "chhindwara"),
    ("chhindwara",      "seoni"),
    ("seoni",           "balaghat"),

    # NH7: Narsinghpur – Mandla – Jabalpur
    ("narsinghpur",     "mandla"),
    ("mandla",          "dindori"),
    ("dindori",         "shahdol"),
    ("shahdol",         "anuppur"),
    ("shahdol",         "umariya"),
    ("umariya",         "birsinghpur"),
    ("birsinghpur",     "katni"),
    ("katni",           "maihar"),
    ("maihar",          "satna"),

    # NH3: Gwalior – Morena – Bhind
    ("gwalior",         "morena"),
    ("morena",          "bhind"),
    ("gwalior",         "datia"),
    ("gwalior",         "dabra"),
    ("dabra",           "lahar"),
    ("gwalior",         "shivpuri"),
    ("shivpuri",        "guna"),
    ("guna",            "raghogarh"),
    ("guna",            "ashoknagar"),
    ("ashoknagar",      "mungaoli"),
    ("guna",            "pichhore"),
    ("pichhore",        "bhopal"),        # via Narsinghgarh / Rajgarh corridor
    ("sheopur",         "gwalior"),
    ("shivpuri",        "datia"),

    # NH26: Jhansi–Sagar (passes through Chhatarpur / Tikamgarh)
    ("chhatarpur",      "damoh"),

    # Hoshangabad – Harda – Khargone corridor
    ("hoshangabad",     "harda"),
    ("harda",           "khargone"),

    # Betul – Hoshangabad connector
    ("betul",           "hoshangabad"),

    # Bhopal – Berasia – Vidisha
    ("bhopal",          "berasia"),
    ("berasia",         "vidisha"),
    ("berasia",         "khurai"),

    # Sagar – Bina – Vidisha corridor
    ("sagar",           "khurai"),
    ("khurai",          "bina"),
    ("bina",            "vidisha"),
    ("bina",            "ashoknagar"),

    # Sagar – Damoh – Katni – Jabalpur
    ("damoh",           "sihora"),
    ("sihora",          "jabalpur"),

    # ── BHOPAL URBAN CORRIDORS ──────────────────────────────────────────────
    # Old City / Station area
    ("bhopal",          "bhopal_station"),
    ("bhopal_station",  "nadra_bus"),
    ("nadra_bus",       "royal_market"),
    ("royal_market",    "kamla_park"),
    ("kamla_park",      "polytechnic"),
    ("polytechnic",     "roshanpura"),
    ("roshanpura",      "new_market"),
    ("new_market",      "tt_nagar"),
    ("new_market",      "mata_mandir"),
    ("mata_mandir",     "manit"),
    ("manit",           "shahpura"),
    ("shahpura",        "kolar_road"),
    ("kolar_road",      "danish_kunj"),

    # West Bhopal (VIP Road / Airport)
    ("bhopal",          "royal_market"),
    ("royal_market",    "vip_road"),
    ("vip_road",        "lalghati"),
    ("lalghati",        "bairagarh"),
    ("bairagarh",       "airport"),
    ("airport",         "gandhi_nagar"),
    ("bairagarh",       "sehore"),
    ("lalghati",        "ayodhya_bypass"),

    # Central arteries
    ("roshanpura",      "shivaji_nagar"),
    ("shivaji_nagar",   "stop_12"),
    ("stop_12",         "bittan_market"),
    ("bittan_market",   "arera_colony"),
    ("roshanpura",      "mp_nagar"),
    ("shivaji_nagar",   "mp_nagar"),
    ("mp_nagar",        "mp_nagar_zone2"),
    ("mp_nagar_zone2",  "chetak_bridge"),
    ("chetak_bridge",   "isbt"),
    ("isbt",            "govindpura"),
    ("govindpura",      "bhel_jubilee"),
    ("bhel_jubilee",    "piplani"),

    # North corridor (Ayodhya Bypass / Karond)
    ("bhopal_station",  "bhanpur"),
    ("bhanpur",         "ayodhya_bypass"),
    ("ayodhya_bypass",  "isbt"),
    ("ayodhya_bypass",  "piplani"),
    ("bhopal_north",    "bhanpur"),
    ("bhopal_north",    "suraj_nagar"),
    ("suraj_nagar",     "khajuri_bypass"),
    ("khajuri_bypass",  "mandideep"),
    ("chhola_mandir",   "bhanpur"),
    ("chhola_mandir",   "govindpura"),

    # South Bhopal (RKMP / Hoshangabad Road / Kolar)
    ("mp_nagar",        "rkmp_station"),
    ("rkmp_station",    "arera_colony"),
    ("arera_colony",    "bittan_market"),
    ("arera_colony",    "shahpura"),
    ("rkmp_station",    "bagsewaniya"),
    ("bagsewaniya",     "misrod"),
    ("misrod",          "samardha"),
    ("samardha",        "mandideep"),
    ("danish_kunj",     "samardha"),
    ("habibganj_jn",    "rkmp_station"),
    ("habibganj_jn",    "mp_nagar"),
    ("habibganj_jn",    "nehru_nagar"),
    ("nehru_nagar",     "arera_colony"),
    ("nehru_nagar",     "bagsewaniya"),
    ("neelbad",         "samardha"),
    ("neelbad",         "ratibad"),
    ("ratibad",         "mandideep"),

    # Bhopal → NH bypass → national arteries
    ("piplani",         "bhopal_bypass_e"),
    ("bhopal_bypass_e", "mandideep"),
    ("bhopal_bypass_e", "raisen"),

    # ── INDORE URBAN ────────────────────────────────────────────────────────
    ("indore",          "indore_station"),
    ("indore_station",  "rajwada"),
    ("rajwada",         "chhoti_gwaltoli"),
    ("indore",          "palasia"),
    ("palasia",         "vijay_nagar"),
    ("vijay_nagar",     "super_corridor"),
    ("indore",          "lasudia"),
    ("lasudia",         "super_corridor"),
    ("indore",          "bypass_indore"),

    # ── JABALPUR URBAN ──────────────────────────────────────────────────────
    ("jabalpur",        "jabalpur_station"),
    ("jabalpur_station","madan_mahal"),
    ("jabalpur",        "vijay_nagar_jbp"),
    ("jabalpur",        "adhartal"),
    ("adhartal",        "vijay_nagar_jbp"),

    # ── GWALIOR URBAN ───────────────────────────────────────────────────────
    ("gwalior",         "gwalior_station"),
    ("gwalior_station", "lashkar"),
    ("lashkar",         "morar"),
    ("gwalior",         "thatipur"),
    ("thatipur",        "morar"),

    # ── UJJAIN URBAN ────────────────────────────────────────────────────────
    ("ujjain",          "ujjain_station"),
    ("ujjain_station",  "mahakaleshwar"),
    ("mahakaleshwar",   "freeganj"),
    ("freeganj",        "ujjain_station"),
]


def query_route(src_lat, src_lon, dst_lat, dst_lon):
    """Query Valhalla for a route. Returns (shape, dist_km, dur_mins, maneuvers) or None."""
    req = {
        "locations": [
            {"lat": src_lat, "lon": src_lon},
            {"lat": dst_lat, "lon": dst_lon}
        ],
        "costing": "auto",
        "directions_options": {"units": "kilometers"}
    }
    try:
        res = requests.post(VALHALLA_URL, json=req, timeout=10)
        if res.status_code == 200:
            data = res.json()
            trip = data.get("trip", {})
            summary = trip.get("summary", {})
            legs = trip.get("legs", [])
            if legs:
                leg = legs[0]
                return (
                    leg.get("shape", ""),
                    round(summary.get("length", 0.0), 2),
                    round(summary.get("time", 0.0) / 60.0, 1),
                    [
                        {"instruction": m.get("instruction", ""), "length": m.get("length", 0)}
                        for m in leg.get("maneuvers", [])
                    ]
                )
    except Exception as exc:
        pass
    return None


def main():
    # Check Valhalla availability
    try:
        status = requests.get("http://localhost:8002/status", timeout=5)
        if status.status_code != 200:
            print("ERROR: Valhalla returned non-200 on /status. Is it running?")
            sys.exit(1)
        print(f"Valhalla OK: {status.json().get('version', '?')}")
    except Exception as exc:
        print(f"ERROR: Cannot reach Valhalla at localhost:8002 – {exc}")
        print("Start it with:  docker start valhalla-service")
        sys.exit(1)

    nodes_dict = {n["id"]: n for n in NODES}
    edges = []
    errors = []
    total = len(EDGE_PAIRS)

    print(f"Querying {total} road corridor pairs ({total * 2} directed edges expected)…\n")

    for idx, (a_id, b_id) in enumerate(EDGE_PAIRS):
        if a_id not in nodes_dict:
            errors.append(f"Unknown node: {a_id}")
            continue
        if b_id not in nodes_dict:
            errors.append(f"Unknown node: {b_id}")
            continue

        a = nodes_dict[a_id]
        b = nodes_dict[b_id]

        # Forward
        fwd = query_route(a["lat"], a["lon"], b["lat"], b["lon"])
        if fwd:
            shape, dist, dur, maneuvers = fwd
            edges.append({"from": a_id, "to": b_id, "distanceKm": dist,
                          "durationMins": dur, "shape": shape, "maneuvers": maneuvers})
        else:
            errors.append(f"No route: {a_id} → {b_id}")

        # Reverse
        rev = query_route(b["lat"], b["lon"], a["lat"], a["lon"])
        if rev:
            shape_r, dist_r, dur_r, maneuvers_r = rev
            edges.append({"from": b_id, "to": a_id, "distanceKm": dist_r,
                          "durationMins": dur_r, "shape": shape_r, "maneuvers": maneuvers_r})
        else:
            errors.append(f"No route: {b_id} → {a_id}")

        pct = int((idx + 1) / total * 100)
        sym = "✓" if fwd and rev else "~" if (fwd or rev) else "✗"
        dist_label = f"{fwd[1]:.1f} km" if fwd else "FAIL"
        print(f"[{pct:3d}%] {sym} {a['name']} ↔ {b['name']}: {dist_label}")

    os.makedirs("assets/routing", exist_ok=True)
    out = {
        "version": "2.0",
        "region": "Central India – Full Road Network",
        "nodes": NODES,
        "edges": edges,
    }
    with open(OUTPUT_PATH, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))  # compact – no indent to save space

    size_kb = os.path.getsize(OUTPUT_PATH) // 1024
    print(f"\n{'=' * 60}")
    print(f"Done!  {len(NODES)} nodes | {len(edges)} directed edges → {OUTPUT_PATH} ({size_kb} KB)")
    if errors:
        print(f"\nWarnings ({len(errors)}):")
        for e in errors[:20]:
            print(f"  • {e}")
        if len(errors) > 20:
            print(f"  … and {len(errors) - 20} more")


if __name__ == "__main__":
    main()
