import Foundation

/// The busiest airports and India's and Japan's: a barcode has only their codes, and a pass needs the city it goes to and the clocks there.
public enum WalletAirports {
    public struct Airport: Equatable, Sendable {
        public var code: String
        public var city: String
        public var zone: String
    }

    /// Each line: a time zone, then its airports
    private static let table = """
    Asia/Kolkata: DEL Delhi, BOM Mumbai, NMI Mumbai, BLR Bengaluru, HYD Hyderabad, MAA Chennai, CCU Kolkata, COK Kochi, AMD Ahmedabad, PNQ Pune, GOI Goa, GOX Goa, TRV Thiruvananthapuram, CCJ Kozhikode, CNN Kannur, CJB Coimbatore, IXM Madurai, TRZ Tiruchirappalli, IXE Mangaluru, MYQ Mysuru, VTZ Visakhapatnam, VGA Vijayawada, TIR Tirupati, BBI Bhubaneswar, RPR Raipur, NAG Nagpur, IDR Indore, BHO Bhopal, JLR Jabalpur, STV Surat, BDQ Vadodara, RAJ Rajkot, HSR Rajkot, BHJ Bhuj, UDR Udaipur, JAI Jaipur, JDH Jodhpur, JSA Jaisalmer, ATQ Amritsar, IXC Chandigarh, DED Dehradun, DHM Dharamshala, KUU Kullu, SXR Srinagar, IXJ Jammu, IXL Leh, LKO Lucknow, VNS Varanasi, AYJ Ayodhya, IXD Prayagraj, KNU Kanpur, GOP Gorakhpur, AGR Agra, GWL Gwalior, PAT Patna, GAY Gaya, IXR Ranchi, IXB Bagdogra, GAU Guwahati, DIB Dibrugarh, IXS Silchar, IXA Agartala, IMF Imphal, AJL Aizawl, SHL Shillong, DMU Dimapur, IXZ Port Blair, HBX Hubballi, IXG Belagavi, IXU Aurangabad, SAG Shirdi, NDC Nanded
    Asia/Tokyo: HND Tokyo, NRT Tokyo, KIX Osaka, ITM Osaka, UKB Kobe, NGO Nagoya, CTS Sapporo, OKD Sapporo, FUK Fukuoka, OKA Okinawa, KOJ Kagoshima, KMJ Kumamoto, NGS Nagasaki, OIT Oita, KMI Miyazaki, KKJ Kitakyushu, HSG Saga, HIJ Hiroshima, OKJ Okayama, TAK Takamatsu, MYJ Matsuyama, KCZ Kochi (Japan), TKS Tokushima, YGJ Yonago, IZO Izumo, SDJ Sendai, AOJ Aomori, AXT Akita, KIJ Niigata, KMQ Komatsu, TOY Toyama, FSZ Shizuoka, IBR Ibaraki, HKD Hakodate, AKJ Asahikawa, KUH Kushiro, MMB Memanbetsu, OBO Obihiro, ISG Ishigaki, MMY Miyako
    Asia/Seoul: ICN Seoul, GMP Seoul, PUS Busan, CJU Jeju
    Asia/Shanghai: PEK Beijing, PKX Beijing, PVG Shanghai, SHA Shanghai, CAN Guangzhou, SZX Shenzhen, CTU Chengdu, TFU Chengdu, CKG Chongqing, KMG Kunming, XIY Xi'an, HGH Hangzhou
    Asia/Hong_Kong: HKG Hong Kong
    Asia/Macau: MFM Macau
    Asia/Taipei: TPE Taipei, TSA Taipei, KHH Kaohsiung
    Asia/Singapore: SIN Singapore
    Asia/Kuala_Lumpur: KUL Kuala Lumpur, PEN Penang, LGK Langkawi, BKI Kota Kinabalu
    Asia/Bangkok: BKK Bangkok, DMK Bangkok, HKT Phuket, CNX Chiang Mai, KBV Krabi, USM Koh Samui
    Asia/Ho_Chi_Minh: SGN Ho Chi Minh City, HAN Hanoi, DAD Da Nang, PQC Phu Quoc
    Asia/Phnom_Penh: PNH Phnom Penh
    Asia/Jakarta: CGK Jakarta
    Asia/Makassar: DPS Bali
    Asia/Manila: MNL Manila, CEB Cebu
    Asia/Colombo: CMB Colombo
    Asia/Kathmandu: KTM Kathmandu
    Asia/Dhaka: DAC Dhaka
    Asia/Thimphu: PBH Paro
    Asia/Yangon: RGN Yangon
    Asia/Karachi: KHI Karachi, LHE Lahore, ISB Islamabad
    Indian/Maldives: MLE Malé
    Indian/Mauritius: MRU Mauritius
    Asia/Dubai: DXB Dubai, DWC Dubai, AUH Abu Dhabi, SHJ Sharjah, MCT Muscat
    Asia/Qatar: DOH Doha
    Asia/Bahrain: BAH Bahrain
    Asia/Kuwait: KWI Kuwait
    Asia/Riyadh: RUH Riyadh, JED Jeddah, DMM Dammam, MED Medina
    Asia/Amman: AMM Amman
    Asia/Beirut: BEY Beirut
    Asia/Jerusalem: TLV Tel Aviv
    Asia/Tashkent: TAS Tashkent
    Asia/Almaty: ALA Almaty
    Asia/Tbilisi: TBS Tbilisi
    Asia/Baku: GYD Baku
    Europe/Istanbul: IST Istanbul, SAW Istanbul, AYT Antalya
    Europe/London: LHR London, LGW London, STN London, LTN London, LCY London, MAN Manchester, EDI Edinburgh, BHX Birmingham, GLA Glasgow
    Europe/Dublin: DUB Dublin
    Europe/Paris: CDG Paris, ORY Paris, NCE Nice, LYS Lyon
    Europe/Amsterdam: AMS Amsterdam
    Europe/Brussels: BRU Brussels
    Europe/Berlin: FRA Frankfurt, MUC Munich, BER Berlin, DUS Düsseldorf, HAM Hamburg
    Europe/Zurich: ZRH Zurich, GVA Geneva
    Europe/Vienna: VIE Vienna
    Europe/Prague: PRG Prague
    Europe/Budapest: BUD Budapest
    Europe/Warsaw: WAW Warsaw
    Europe/Copenhagen: CPH Copenhagen
    Europe/Stockholm: ARN Stockholm
    Europe/Oslo: OSL Oslo
    Europe/Helsinki: HEL Helsinki
    Atlantic/Reykjavik: KEF Reykjavik
    Europe/Madrid: MAD Madrid, BCN Barcelona, AGP Málaga, PMI Palma
    Europe/Lisbon: LIS Lisbon, OPO Porto
    Europe/Rome: FCO Rome, MXP Milan, LIN Milan, VCE Venice, NAP Naples
    Europe/Athens: ATH Athens
    Europe/Moscow: SVO Moscow, DME Moscow
    Africa/Cairo: CAI Cairo
    Africa/Casablanca: CMN Casablanca
    Africa/Addis_Ababa: ADD Addis Ababa
    Africa/Nairobi: NBO Nairobi
    Africa/Lagos: LOS Lagos
    Africa/Johannesburg: JNB Johannesburg, CPT Cape Town
    America/New_York: JFK New York, EWR New York, LGA New York, BOS Boston, IAD Washington, DCA Washington, PHL Philadelphia, ATL Atlanta, MIA Miami, FLL Fort Lauderdale, MCO Orlando, CLT Charlotte, DTW Detroit
    America/Chicago: ORD Chicago, MDW Chicago, DFW Dallas, IAH Houston, AUS Austin, MSP Minneapolis
    America/Denver: DEN Denver, SLC Salt Lake City
    America/Phoenix: PHX Phoenix
    America/Los_Angeles: LAX Los Angeles, SFO San Francisco, SJC San Jose, SAN San Diego, SEA Seattle, LAS Las Vegas, PDX Portland
    Pacific/Honolulu: HNL Honolulu
    America/Toronto: YYZ Toronto, YUL Montreal
    America/Vancouver: YVR Vancouver
    America/Mexico_City: MEX Mexico City
    America/Cancun: CUN Cancún
    America/Panama: PTY Panama City
    America/Bogota: BOG Bogotá
    America/Lima: LIM Lima
    America/Santiago: SCL Santiago
    America/Sao_Paulo: GRU São Paulo, GIG Rio de Janeiro
    America/Argentina/Buenos_Aires: EZE Buenos Aires
    Australia/Sydney: SYD Sydney
    Australia/Melbourne: MEL Melbourne
    Australia/Brisbane: BNE Brisbane
    Australia/Perth: PER Perth
    Australia/Adelaide: ADL Adelaide
    Pacific/Auckland: AKL Auckland
    """

    public static let all: [Airport] = table.split(separator: "\n").flatMap { line -> [Airport] in
        guard let colon = line.firstIndex(of: ":") else { return [] }
        let zone = line[..<colon].trimmingCharacters(in: .whitespaces)
        return line[line.index(after: colon)...].components(separatedBy: ", ").compactMap { t in
            let p = t.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
            return p.count == 2 && p[0].count == 3 ? Airport(code: String(p[0]), city: String(p[1]), zone: zone) : nil
        }
    }
    private static let byCode = Dictionary(all.map { ($0.code, $0) }) { a, _ in a }
    private static let byCity = Dictionary(grouping: all) { WalletPlain.letters($0.city) }

    public static func airport(_ code: String) -> Airport? { byCode[code] }
    /// The airport of a city that has only one here ("Delhi"); nil for Tokyo.
    static func only(in city: String) -> Airport? {
        var t = WalletPlain.letters(city)
        if t.hasPrefix("NEW DELHI") { t = "DELHI" }
        return byCity[t].flatMap { $0.count == 1 ? $0[0] : nil }
    }
    /// A city named in an address
    static func city(in address: String) -> String? {
        let words = " " + WalletPlain.letters(address) + " "
        return byCity.keys.filter { words.contains(" " + $0 + " ") }.max { ($0.count, $1) < ($1.count, $0) }.flatMap { byCity[$0]?.first?.city }
    }

    /// Minutes from UTC there, when its clocks show `local`
    static func offset(_ zone: String, at local: String) -> Int? {
        guard let z = TimeZone(identifier: zone), WalletTimes.day(local) != nil, let d = WalletTimes.date(local) else { return nil }
        let near = z.secondsFromGMT(for: d)
        return z.secondsFromGMT(for: d.addingTimeInterval(TimeInterval(-near))) / 60
    }

    /// The city a flight goes to and the clocks at both ends, where the pass doesn't say.
    public static func fill(_ f: inout WalletForm) {
        guard f.kind == "pass", f.type == "flight" else { return }
        let from = airport(f["from"]), to = airport(f["to"])
        if f["place"].isEmpty, let to { f["place"] = to.city }
        if f["zone"].isEmpty, let from, let m = offset(from.zone, at: f["start"]) { f["zone"] = String(m) }
        if f["zone_end"].isEmpty, let to, let m = offset(to.zone, at: f["end"].isEmpty ? f["start"] : f["end"]) { f["zone_end"] = String(m) }
    }
}

/// Text made plain to be compared
enum WalletPlain {
    /// Capitals without accents, anything else a space: "Málaga (AGP)" -> "MALAGA AGP"
    static func letters(_ t: String) -> String {
        let up = t.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).uppercased()
        return up.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    static func glued(_ t: String) -> String { letters(t).replacingOccurrences(of: " ", with: "") }

    private static let titles: Set<String> = ["MR", "MRS", "MS", "MISS", "MSTR", "DR", "PROF"]
    /// "SAMPLE/SOMEONE MR", "Someone Sample" and a shortened "SAMPLE/SOMEO" are one person.
    static func samePerson(_ a: String, _ b: String) -> Bool {
        func parts(_ t: String) -> [String] { letters(t).split(separator: " ").map(String.init).filter { !titles.contains($0) } }
        let p = parts(a), q = parts(b), pp = p.joined(), qq = q.joined()
        if p.isEmpty || q.isEmpty { return false }
        return p.allSatisfy { qq.contains($0) } || q.allSatisfy { pp.contains($0) }
    }
    /// "NX", "0412" and "", "NX 412" are one number: "NX412"
    static func number(_ carrier: String, _ line: String) -> String {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return "" }
        let l = glued(line), c = glued(carrier)
        let digits = l.reversed().prefix { !$0.isLetter }.count
        let head = String(l.dropLast(digits)), tail = String(l.suffix(digits).drop { $0 == "0" })
        return (head.isEmpty ? c : head) + tail
    }
}
