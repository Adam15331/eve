import Foundation

/// Words the second listener should expect, chosen from what the first one roughly heard. Someone asking for "the weather in Boston" gets place names, so "Bali" has a fair chance.
/// Nothing here changes what was heard by itself: the listener only leans towards these words when the sound is close.
enum Hints {
    enum Kind: CaseIterable { case places, apps, names, money }

    /// The most words given at once. More is worse twice over: listening takes longer (measured: half as long again at 26 words, three times at 200) and the right word starts to lose.
    static let most = 60

    static func words(for heard: String) -> [String] {
        let k = kinds(heard); if k.isEmpty { return [] }
        let said = heard.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map { sound(String($0)) }.filter { !$0.isEmpty }
        // one word, or two together: "Aby Dhabi" was one place
        let bits = said.filter { !plain.contains($0) } + zip(said, said.dropFirst()).filter { !plain.contains($0) || !plain.contains($1) }.map { $0 + $1 }
        var out: [String] = [], seen = Set<String>(), room = most - always.count
        func add(_ l: [String], _ n: Int) { var n = n; for w in l where n > 0 && room > 0 && seen.insert(w.lowercased()).inserted { out.append(w); n -= 1; room -= 1 } }
        for w in always { seen.insert(w.lowercased()) }
        let share = room / k.count
        for x in k { let l = list(x); add(near(l, bits), share * 2 / 3); add(l.map(\.word), share / 3) }
        return out + always
    }

    /// The words of a list that sound most like something in the sentence, closest first.
    private static func near(_ l: [Entry], _ bits: [[UInt8]]) -> [String] {
        l.compactMap { e -> (String, Double)? in
            let d = bits.map { far(e.sound, $0) }.min() ?? 1
            return d <= 0.6 ? (e.word, d) : nil
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    struct Entry { let word: String, sound: [UInt8] }
    private static func entries(_ l: [String]) -> [Entry] { l.map { Entry(word: $0, sound: sound($0)) } }

    /// Roughly how a word sounds: accents off, letters that sound alike (or that accents swap) made the same, doubles single. "Karachi" and "Carachi" come out equal.
    static func sound(_ w: String) -> [UInt8] {
        var s = w.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).filter { $0 >= "a" && $0 <= "z" }
        for (a, b) in [("ph", "f"), ("ck", "k"), ("sh", "c"), ("ch", "c"), ("kh", "k"), ("gh", "g"), ("th", "t"), ("dh", "d"), ("q", "k"), ("x", "ks")] { s = s.replacingOccurrences(of: a, with: b == "c" ? "C" : b) }
        var o: [UInt8] = []
        for c in s.utf8 {
            let m: UInt8 = switch c { case UInt8(ascii: "c"): UInt8(ascii: "k"); case UInt8(ascii: "z"): UInt8(ascii: "s"); case UInt8(ascii: "w"): UInt8(ascii: "v"); case UInt8(ascii: "y"): UInt8(ascii: "i"); case UInt8(ascii: "j"): UInt8(ascii: "g"); default: c }
            if o.last != m { o.append(m) }
        }
        return o
    }

    /// How different two sounds are, 0 (same) to 1. Swapping vowels, or b/p, d/t, g/k, v/f, l/r, m/n, costs less than swapping anything else.
    static func far(_ a: [UInt8], _ b: [UInt8]) -> Double {
        let n = max(a.count, b.count); if n == 0 { return 1 }; if Double(abs(a.count - b.count)) > 0.6 * Double(n) { return 1 }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: b.count + 1) { row in
            for j in 0...b.count { row[j] = Double(j) * 0.8 }
            for i in 0..<a.count {
                var last = row[0]; row[0] = Double(i + 1) * 0.8
                for j in 0..<b.count { let up = row[j + 1]; row[j + 1] = min(up + 0.8, row[j] + 0.8, last + swap(a[i], b[j])); last = up }
            }
            return row[b.count] / Double(n)
        }
    }
    private static let group: [UInt8] = { var g = [UInt8](repeating: 0, count: 128); for (i, s) in ["aeiou", "bpvf", "dt", "gkC", "sC", "lr", "mn"].enumerated() { for c in s.utf8 where g[Int(c)] == 0 { g[Int(c)] = UInt8(i + 1) } }; return g }()
    private static func swap(_ x: UInt8, _ y: UInt8) -> Double {
        if x == y { return 0 }
        if group[Int(x)] != 0 && group[Int(x)] == group[Int(y)] { return 0.4 }
        // Accent swaps across groups: sh/ch <-> s/z, th/dh (t/d) <-> s/z.
        let a = min(x, y), b = max(x, y)
        if (a == UInt8(ascii: "C") && b == UInt8(ascii: "s")) || (b == UInt8(ascii: "s") && (a == UInt8(ascii: "d") || a == UInt8(ascii: "t"))) { return 0.4 }
        return 1
    }

    /// Everyday words that are never the name being looked for.
    private static let plain = Set(cut("the, a, an, in, on, of, to, for, from, at, is, it, it's, its, and, or, my, me, i, you, what, what's, whats, how, who, when, where, will, can, could, would, please, hey, eve, weather, whether, whats the, today, tomorrow, tonight, this, that, weekend, week, now, time, like, hot, cold, warm, rain, far, find, show, map, maps, flight, flights, open, close, quit, launch, start, call, send, message, text, email, write, reply, tell, remind, about, meeting, much, many, convert, worth, hundred, thousand, turn, get, go").map(sound))

    /// What the sentence is about. It can be several things ("message Omar the weather in Bali"), or nothing: most everyday requests need no help, and wrong hints could only hurt them.
    static func kinds(_ heard: String) -> [Kind] {
        let w = heard.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "$" && $0 != "'" && $0 != "’" }).map(String.init), low = w.map { $0.lowercased() }, s = " " + low.joined(separator: " ") + " "
        func has(_ l: [String]) -> Bool { l.contains { s.contains($0) } }
        // "call Omar", "open Spotify": the next word has to be a name, not "the", "my", "it"
        // and the verb has to begin the request ("text Omar", "can you text Omar", not "make the text bigger")
        func slot(_ l: [String]) -> Bool {
            l.contains { x in s.range(of: x).map { r in
                let before = s[..<r.lowerBound].split(separator: " ").last.map(String.init), next = s[r.upperBound...].split(separator: " ").first.map(String.init)
                return (before == nil || starts.contains(before!)) && next != nil && !common.contains(next!)
            } ?? false }
        }
        var k: [Kind] = []
        if has(placeSigns) { k.append(.places) }
        if slot(appSigns) { k.append(.apps) }
        if slot(nameSigns) { k.append(.names) }
        if has(moneySigns) || s.contains("$") { k.append(.money) }
        // a capital letter in the middle: it heard a name of some kind
        let first = Set(heard.split(whereSeparator: { ".?!".contains($0) }).compactMap { $0.split(separator: " ").first.map(String.init) })
        if k.isEmpty, zip(w, low).dropFirst().contains(where: { !first.contains($0) && $0.first!.isUppercase && $1.count > 2 && !$1.hasPrefix("i'") && !$1.hasPrefix("i’") && !known.contains($1) }) { k = [.names, .places] }
        return k
    }

    private static func list(_ k: Kind) -> [Entry] { switch k { case .places: placeEntries; case .apps: installed(); case .names: nameEntries; case .money: moneyEntries } }
    private static let placeEntries = entries(places), nameEntries = entries(names), moneyEntries = entries(money)

    /// Reads the lists and the app names ahead of time, so the first question isn't the slow one. Call once in the background when listening starts.
    static func warm() { for k in Kind.allCases { _ = list(k) } }

    // Each sign is whole words, with a space on both sides.
    private static func signs(_ s: String) -> [String] { cut(s).map { " \($0) " } }
    private static let placeSigns = signs("weather in, weather like in, whether in, weather for, weather at, forecast for, forecast in, temperature in, hot is it in, cold is it in, warm is it in, how hot, how cold, how warm, rain in, raining in, snow in, snowing in, sunny in, humid in, time in, time is it in, time it is in, time zone, flight, flights, fly to, fly from, flying to, airport, hotel in, hotels in, directions to, how far, distance, drive to, route to, get to, way to, on the map, on a map, on maps, in maps, trip to, travel to, holiday in, vacation in, visa for, capital of, population of, sunrise in, sunset in, prayer time in, prayer times in, where is, restaurants in, will it rain")
    private static let appSigns = signs("open, open up, launch, start, play, quit, close, force quit, switch to, install, uninstall, minimize, hide")
    private static let nameSigns = signs("call, ring, phone, facetime, message, message to, text, email, email to, mail to, write to, reply to, tell, send, invite, meeting with, birthday of")
    private static let moneySigns = signs("dollar, dollars, euro, euros, pounds, dirham, dirhams, riyal, riyals, dinar, dinars, rupee, rupees, currency, exchange rate, convert")
    private static let common = Set(cut("the, a, an, my, your, his, her, our, their, this, that, these, those, it, them, me, him, us, all, any, some, new, to, from, and, or, in, on, up, down, off, out, over, back, about, with, for, every, everything, another, everyone, when, if, what, how, playing, recording, number, last, next, first, one, two"))
    private static let starts = Set(cut("please, to, and, then, you, eve, just, now, a, an, let's, i'll, will, must, should"))
    private static let known = Set(cut("spanish, french, arabic, german, italian, chinese, japanese, korean, hindi, urdu, russian, turkish, portuguese, dutch, monday, tuesday, wednesday, thursday, friday, saturday, sunday, january, february, march, april, may, june, july, august, september, october, november, december, pdf, eve, english, mac, wifi, wi, fi, bluetooth, youtube, google, whatsapp, spotify, chrome, safari, gmail, netflix, instagram, tiktok, chatgpt, word, excel, christmas, ramadan, eid"))

    /// In every list that is given: Eve's own name and the apps people name most.
    static let always = cut("Eve, Chess, WhatsApp, YouTube, Spotify, Google Chrome, Safari, Gmail, Netflix, Instagram, TikTok, ChatGPT")

    // MARK: apps on this Mac

    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: (words: [Entry], at: Date)?

    /// Names of the apps on this Mac, read from the application folders (no permission needed) and kept for ten minutes.
    static func installed() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        if let f = found, abs(f.at.timeIntervalSinceNow) < 600 { return f.words }
        let home = NSHomeDirectory(), dirs = ["/Applications", home + "/Applications", home + "/Applications/Chrome Apps.localized", "/System/Applications", "/Applications/Utilities", "/System/Applications/Utilities"]
        var w: [String] = []
        for d in dirs { w += ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.sorted().map { spoken(String($0.dropLast(4))) } }
        w += cut("Finder, FaceTime, Calculator, Discord, Telegram, Zoom, Slack, Snapchat, Facebook, Messenger, Steam, Roblox, Minecraft, Downloads, Documents, Desktop, System Settings")
        let e = entries(w); found = (e, Date()); return e
    }
    /// "FindMy" is said "Find My", "zoom.us" is said "Zoom".
    static func spoken(_ n: String) -> String {
        if n == "zoom.us" { return "Zoom" }; if n == "FindMy" { return "Find My" }; if n == "VoiceMemos" { return "Voice Memos" }
        return n.replacingOccurrences(of: "_", with: " ")
    }

    // MARK: lists, the most asked-for first

    static func cut(_ s: String) -> [String] { s.split(whereSeparator: { $0 == "," || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    static let places = cut("""
        London, Paris, New York, Dubai, Tokyo, Istanbul, Bali, Singapore, Rome, Barcelona, Bangkok, Los Angeles, Abu Dhabi, Madrid, Amsterdam, Hong Kong, Sydney, Cairo, Mumbai, Delhi, Riyadh, Jeddah, Doha, Mecca, Medina, Beirut, Amman, Kuwait City, Muscat, Manama
        Sharjah, Ajman, Al Ain, Ras Al Khaimah, Fujairah, Umm Al Quwain, Dammam, Khobar, Taif, Abha, Tabuk, AlUla, Salalah, Nizwa, Lusail, Baghdad, Basra, Erbil, Mosul, Damascus, Aleppo, Tripoli, Sidon, Byblos, Jerusalem, Gaza, Ramallah, Tel Aviv, Haifa, Aqaba, Petra, Irbid, Sana'a, Aden, Tehran, Isfahan, Shiraz, Mashhad
        Alexandria, Giza, Luxor, Aswan, Hurghada, Sharm El Sheikh, Dahab, Khartoum, Benghazi, Tunis, Sousse, Djerba, Algiers, Oran, Casablanca, Marrakesh, Rabat, Fez, Tangier, Agadir, Chefchaouen, Nouakchott, Dakar, Banjul, Bamako, Conakry, Freetown, Monrovia, Abidjan, Accra, Kumasi, Lomé, Cotonou, Lagos, Abuja, Kano, Ibadan, Port Harcourt, Niamey, Ouagadougou, Yaoundé, Douala, Libreville, Kinshasa, Luanda, Addis Ababa, Asmara, Djibouti, Mogadishu, Hargeisa, Nairobi, Mombasa, Kampala, Entebbe, Kigali, Bujumbura, Dar es Salaam, Zanzibar, Arusha, Dodoma, Lilongwe, Lusaka, Harare, Victoria Falls, Maputo, Gaborone, Windhoek, Johannesburg, Cape Town, Durban, Pretoria, Antananarivo, Mauritius, Seychelles, Réunion, Cape Verde
        Karachi, Lahore, Islamabad, Rawalpindi, Peshawar, Faisalabad, Multan, Quetta, Kabul, Kandahar, Herat, Bangalore, Bengaluru, Chennai, Hyderabad, Kolkata, Pune, Ahmedabad, Jaipur, Goa, Kochi, Kerala, Lucknow, Agra, Varanasi, Amritsar, Chandigarh, Surat, Indore, Nagpur, Udaipur, Srinagar, Kashmir, Punjab, Gujarat, Rajasthan, Colombo, Kandy, Galle, Dhaka, Chittagong, Sylhet, Kathmandu, Pokhara, Thimphu, Maldives, Malé
        Phuket, Pattaya, Chiang Mai, Krabi, Koh Samui, Hua Hin, Phi Phi, Kuala Lumpur, Langkawi, Penang, Johor Bahru, Malacca, Kota Kinabalu, Kuching, Jakarta, Ubud, Seminyak, Denpasar, Lombok, Yogyakarta, Surabaya, Bandung, Medan, Manila, Cebu, Boracay, Palawan, Davao, Baguio, Hanoi, Ho Chi Minh City, Saigon, Da Nang, Hoi An, Nha Trang, Phu Quoc, Halong Bay, Phnom Penh, Siem Reap, Vientiane, Luang Prabang, Yangon, Mandalay, Brunei, Dili
        Beijing, Shanghai, Shenzhen, Guangzhou, Chengdu, Chongqing, Wuhan, Xi'an, Hangzhou, Nanjing, Macau, Taipei, Kaohsiung, Seoul, Busan, Incheon, Jeju, Pyongyang, Osaka, Kyoto, Hokkaido, Sapporo, Nagoya, Fukuoka, Hiroshima, Okinawa, Yokohama, Nara, Ulaanbaatar, Tashkent, Samarkand, Bukhara, Almaty, Astana, Bishkek, Dushanbe, Ashgabat, Baku, Tbilisi, Batumi, Yerevan
        Ankara, Izmir, Antalya, Bodrum, Cappadocia, Trabzon, Bursa, Fethiye, Marmaris, Athens, Santorini, Mykonos, Crete, Corfu, Rhodes, Thessaloniki, Zakynthos, Nicosia, Larnaca, Limassol, Paphos, Ayia Napa, Cyprus, Valletta, Malta
        Milan, Venice, Florence, Naples, Turin, Bologna, Verona, Pisa, Genoa, Bari, Palermo, Catania, Sicily, Sardinia, Capri, Amalfi, Positano, Lake Como, Tuscany, Vatican City, San Marino, Nice, Cannes, Monaco, Marseille, Lyon, Bordeaux, Toulouse, Strasbourg, Lille, Nantes, Saint-Tropez, Chamonix, Corsica, Provence, Valencia, Seville, Granada, Málaga, Marbella, Ibiza, Mallorca, Menorca, Tenerife, Gran Canaria, Lanzarote, Bilbao, San Sebastián, Zaragoza, Lisbon, Porto, Algarve, Faro, Madeira, Azores, Andorra, Gibraltar
        Berlin, Munich, Frankfurt, Hamburg, Cologne, Düsseldorf, Stuttgart, Dresden, Leipzig, Vienna, Salzburg, Innsbruck, Zurich, Geneva, Bern, Basel, Lucerne, Interlaken, Zermatt, Lausanne, Liechtenstein, Brussels, Bruges, Antwerp, Ghent, Rotterdam, The Hague, Utrecht, Luxembourg, Prague, Budapest, Bratislava, Warsaw, Krakow, Gdansk, Wroclaw, Ljubljana, Lake Bled, Zagreb, Split, Dubrovnik, Belgrade, Sarajevo, Mostar, Podgorica, Kotor, Tirana, Skopje, Pristina, Sofia, Varna, Bucharest, Transylvania, Chisinau, Kyiv, Lviv, Odesa, Minsk, Moscow, Saint Petersburg, Kazan, Sochi, Vladivostok, Vilnius, Riga, Tallinn, Helsinki, Lapland, Rovaniemi, Stockholm, Gothenburg, Malmö, Oslo, Bergen, Tromsø, Copenhagen, Aarhus, Reykjavik, Greenland, Faroe Islands
        Manchester, Birmingham, Liverpool, Leeds, Bristol, Newcastle, Nottingham, Sheffield, Leicester, Oxford, Cambridge, Brighton, Bath, York, Cornwall, Edinburgh, Glasgow, Aberdeen, Inverness, Cardiff, Swansea, Belfast, Dublin, Cork, Galway, Limerick, Jersey, Isle of Man
        Chicago, Miami, San Francisco, Las Vegas, Boston, Washington, Seattle, Houston, Dallas, Austin, San Antonio, Atlanta, Orlando, Tampa, Philadelphia, Phoenix, Denver, San Diego, San Jose, Portland, Detroit, Minneapolis, Nashville, Memphis, New Orleans, Charlotte, Baltimore, Pittsburgh, Cleveland, Cincinnati, Columbus, Indianapolis, Milwaukee, Kansas City, St. Louis, Salt Lake City, Sacramento, Oakland, Palo Alto, Brooklyn, Manhattan, Queens, Buffalo, Jacksonville, Savannah, Charleston, Raleigh, Albuquerque, Tucson, Honolulu, Hawaii, Maui, Alaska, Anchorage, California, Texas, Florida, Arizona, Colorado, Dearborn, Key West
        Toronto, Vancouver, Montreal, Ottawa, Calgary, Edmonton, Quebec City, Winnipeg, Halifax, Mississauga, Banff, Whistler, Niagara Falls, Mexico City, Cancún, Tulum, Playa del Carmen, Cabo San Lucas, Guadalajara, Monterrey, Tijuana, Oaxaca, Puerto Vallarta, Guatemala City, Belize, San Salvador, Tegucigalpa, Managua, Costa Rica, Panama City, Havana, Varadero, Kingston, Montego Bay, Jamaica, Nassau, Bahamas, Bermuda, Port-au-Prince, Santo Domingo, Punta Cana, San Juan, Puerto Rico, Barbados, Trinidad, Port of Spain, Saint Lucia, Antigua, Grenada, Aruba, Curaçao, Turks and Caicos, Cayman Islands
        Bogotá, Medellín, Cartagena, Cali, Caracas, Quito, Guayaquil, Galápagos, Lima, Cusco, Machu Picchu, La Paz, Santa Cruz, Asunción, Montevideo, Buenos Aires, Mendoza, Córdoba, Bariloche, Patagonia, Ushuaia, Santiago, Valparaíso, São Paulo, Rio de Janeiro, Brasília, Salvador, Recife, Fortaleza, Manaus, Florianópolis, Georgetown, Paramaribo
        Melbourne, Brisbane, Perth, Adelaide, Gold Coast, Canberra, Hobart, Darwin, Cairns, Tasmania, Auckland, Wellington, Christchurch, Queenstown, Rotorua, Fiji, Suva, Nadi, Samoa, Tonga, Vanuatu, Tahiti, Bora Bora, New Caledonia, Papua New Guinea, Port Moresby, Guam, Palau
        Afghanistan, Albania, Algeria, Angola, Argentina, Armenia, Australia, Austria, Azerbaijan, Bahrain, Bangladesh, Belarus, Belgium, Benin, Bhutan, Bolivia, Bosnia, Botswana, Brazil, Bulgaria, Cambodia, Cameroon, Canada, Chad, Chile, China, Colombia, Congo, Croatia, Cuba, Czech Republic, Denmark, Ecuador, Egypt, England, Eritrea, Estonia, Ethiopia, Finland, France, Gabon, Gambia, Georgia, Germany, Ghana, Greece, Guatemala, Guinea, Haiti, Honduras, Hungary, Iceland, India, Indonesia, Iran, Iraq, Ireland, Israel, Italy, Ivory Coast, Japan, Jordan, Kazakhstan, Kenya, Kosovo, Kuwait, Kyrgyzstan, Laos, Latvia, Lebanon, Lesotho, Liberia, Libya, Lithuania, Madagascar, Malawi, Malaysia, Mali, Mauritania, Mexico, Moldova, Mongolia, Montenegro, Morocco, Mozambique, Myanmar, Namibia, Nepal, Netherlands, New Zealand, Nicaragua, Niger, Nigeria, North Macedonia, Norway, Oman, Pakistan, Palestine, Panama, Paraguay, Peru, Philippines, Poland, Portugal, Qatar, Romania, Russia, Rwanda, Saudi Arabia, Scotland, Senegal, Serbia, Sierra Leone, Slovakia, Slovenia, Somalia, South Africa, South Korea, South Sudan, Spain, Sri Lanka, Sudan, Suriname, Sweden, Switzerland, Syria, Taiwan, Tajikistan, Tanzania, Thailand, Togo, Tunisia, Turkey, Turkmenistan, Uganda, Ukraine, United Arab Emirates, United Kingdom, United States, Uruguay, Uzbekistan, Venezuela, Vietnam, Wales, Yemen, Zambia, Zimbabwe
        """)
    static let names = cut("""
        Mum, Mom, Dad, Mama, Baba, Mohammed, Muhammad, Ahmed, Ali, Omar, Fatima, Aisha, Sara, Maryam, Yusuf, Khalid, Hassan, Hussein, Ibrahim, Abdullah, Layla, Noor, Zainab, Hamza, Bilal, Tariq, Rashid, Saeed, Sultan, Mansour, Faisal, Majid, Karim, Mustafa, Mahmoud, Amir, Samir, Nabil, Walid, Ziad, Rami, Salma, Huda, Hana, Amina, Khadija, Rania, Dina, Yasmin, Reem, Mona, Nadia, Leila, Abdulrahman, Adnan, Anas, Jamal, Marwan, Osama, Salim, Suleiman, Zayed, Hamad, Hind, Sheikha, Mariam, Ayesha, Zahra
        Priya, Raj, Rahul, Amit, Anjali, Arjun, Deepak, Divya, Kavita, Kiran, Krishna, Lakshmi, Manish, Neha, Nikhil, Nisha, Pooja, Rajesh, Ravi, Rohan, Sanjay, Shreya, Sneha, Sunil, Suresh, Vijay, Vikram, Vivek, Aarav, Ananya, Asha, Ishaan, Meera, Aditya, Gaurav, Harish, Imran, Farhan, Asif, Usman, Zain, Sana, Hira, Saad, Shahid, Nasir, Nimal, Sandeep, Swati, Tanvi, Gurpreet, Harpreet, Manpreet
        James, John, Michael, David, William, Thomas, Daniel, Matthew, Andrew, Joseph, Charlie, George, Harry, Jack, Oliver, Noah, Liam, Lucas, Ethan, Ben, Sam, Alex, Chris, Nick, Tom, Tim, Steve, Peter, Paul, Mark, Luke, Adam, Ryan, Kevin, Brian, Sean, Patrick, Connor, Aidan, Mary, Emma, Olivia, Sophie, Emily, Jessica, Sarah, Laura, Lucy, Grace, Chloe, Hannah, Anna, Kate, Rachel, Rebecca, Jennifer, Lisa, Linda, Susan, Karen, Amy, Alice, Julia, Megan, Siobhan, Niamh, Aoife, Saoirse, Ciara
        María, José, Carlos, Juan, Luis, Miguel, Javier, Diego, Pablo, Alejandro, Fernando, Jorge, Santiago, Sofía, Lucía, Carmen, Isabella, Camila, Valentina, Ana, João, Pedro, Tiago, Rafael, Beatriz, Pierre, Jean, Jacques, François, Louis, Antoine, Camille, Chloé, Élodie, Marie, Giovanni, Marco, Luca, Matteo, Francesca, Giulia, Chiara, Alessandro, Hans, Klaus, Jürgen, Stefan, Lukas, Felix, Greta, Ingrid, Lars, Sven, Erik, Astrid, Freya, Mikkel, Søren, Ivan, Dmitri, Sergei, Vladimir, Natasha, Olga, Svetlana, Anastasia, Tatiana, Ekaterina, Oksana, Andriy, Piotr, Katarzyna, Agnieszka, Milan, Jelena, Nikola, Dimitris, Yiannis, Eleni, Mehmet, Emre, Ayşe, Elif, Zeynep, Burak, Can, Darius, Reza, Shirin, Parisa, Cyrus, Avi, Noa, Yael, Moshe, Ezra
        Wei, Li, Ming, Mei, Xiao, Jing, Chen, Hiroshi, Kenji, Takashi, Yuki, Sakura, Haruto, Akira, Naoko, Min-jun, Ji-woo, Seo-yeon, Hyun, Nguyen, Linh, Minh, Thao, Anh, Budi, Siti, Dewi, Putri, Agus, Wayan, Ketut, Maricel, Jun, Angelo, Somchai, Malee, Kwame, Kofi, Ama, Abena, Chinedu, Chioma, Emeka, Ngozi, Oluwaseun, Tunde, Ade, Folake, Babatunde, Amara, Zola, Thabo, Sipho, Lerato, Nomsa, Wanjiru, Kamau, Achieng, Otieno, Abebe, Tigist, Selam, Dawit, Hodan, Abdi, Kwabena, Fatou, Mamadou, Aminata, Ousmane
        """)
    static let money = cut("""
        dollars, euros, pounds, dirhams, riyals, dinars, rupees, yen, yuan, won, francs, lira, pesos, baht, ringgit, rupiah, dong, shillings, naira, rand, cedi, birr, krona, kroner, zloty, forint, rubles, hryvnia, taka, shekels, reais, cents, US dollars, Canadian dollars, Australian dollars, Singapore dollars, Hong Kong dollars, Saudi riyals, Qatari riyals, Omani rials, Kuwaiti dinars, Bahraini dinars, Jordanian dinars, Egyptian pounds, Lebanese pounds, Moroccan dirhams, Indian rupees, Pakistani rupees, Sri Lankan rupees, Philippine pesos, Mexican pesos, Swiss francs, Turkish lira, Bitcoin, Ethereum, exchange rate
        """)
}
