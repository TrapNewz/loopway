// Made by tools/places.py. Don't change it by hand.

/// code|English|French|state|latitude|longitude|other names
let cityText = """
    ad-alv|Andorra la Vella|Andorre-la-Vieille||42.5|1.5|leu
    ae-auh|Abu Dhabi|Abou Dabi||24.5|54.4|
    ae-dxb|Dubai|Dubaï||25.2|55.3|dub
    af-kbl|Kabul|Kaboul||34.5|69.2|
    al-tia|Tirana|Tirana||41.3|19.8|
    am-evn|Yerevan|Erevan||40.2|44.5|
    ao-lad|Luanda|Luanda||-8.8|13.2|
    ar-bue|Buenos Aires|Buenos Aires||-34.5|-58.7|bua,eze
    ar-cor|Cordoba|Córdoba||-31.4|-64.2|
    at-grz|Graz|Graz||47.1|15.4|
    at-klu|Klagenfurt|Klagenfurt||46.6|14.3|
    at-lnz|Linz|Linz||48.3|14.3|
    at-szg|Salzburg|Salzbourg||47.8|13.0|
    at-vie|?Vienna|Vienne||48.2|16.4|wien
    au-adl|?Adelaide|?Adélaïde||-34.9|138.6|
    au-bne|Brisbane|Brisbane||-27.5|153.0|
    au-cbr|Canberra|Canberra||-35.3|149.1|
    au-hba|Hobart|Hobart||-42.9|147.3|
    au-mel|Melbourne|Melbourne||-37.8|144.9|
    au-per|Perth|Perth||-32.0|115.9|
    au-syd|?Sydney|?Sydney||-33.9|151.2|
    au-xns|New South Wales|Nouvelle-Galles du Sud||-33.9|151.2|
    au-xqd|Queensland|Queensland||-27.5|153.0|
    au-xsa|South Australia|Australie-Méridionale||-34.9|138.6|
    au-xvc|?Victoria|?Victoria||-37.8|144.9|
    au-xwa|Western Australia|Australie-Occidentale||-32.0|115.9|
    az-bak|Baku|Bakou||40.4|49.9|gyd
    ba-nvt|Novi Travnik|Novi Travnik||44.2|17.7|
    ba-sjj|Sarajevo|Sarajevo||43.9|18.4|
    bd-dac|Dhaka|Dacca||23.7|90.4|
    be-anr|Antwerp|Anvers||51.2|4.4|antwerpen
    be-bru|Brussels|Bruxelles||50.8|4.3|brussel
    be-ost|Ostend|Ostende||51.2|2.9|
    bg-sof|?Sofia|?Sofia||42.7|23.3|
    bh-bah|Manama|Manama||26.2|50.6|
    bn-bwn|Bandar Seri Begawan|Bandar Seri Begawan||4.9|114.9|
    bo-lpb|La Paz|La Paz||-16.5|-68.2|
    bo-sre|Sucre|?Sucre||-19.0|-65.3|
    bo-vvi|Santa Cruz|Santa Cruz||-17.8|-63.2|srz
    br-for|Fortaleza|Fortaleza||-3.7|-38.5|
    br-rio|Rio de Janeiro|Rio de Janeiro||-22.9|-43.2|rio,gig
    br-sao|Sao Paulo|São Paulo||-23.5|-46.6|gru
    bs-nas|Nassau|Nassau||25.1|-77.4|
    bt-pbh|Thimphu|Thimphou||27.5|89.6|
    bw-gbe|Gaborone|Gaborone||-24.6|25.9|
    by-msq|Minsk|Minsk||53.9|27.6|
    bz-blp|Belmopan|Belmopan||17.3|-88.8|bcv
    bz-bze|Belize City|Belize City||17.5|-88.2|
    ca-mtr|Montreal|Montréal||45.5|-73.6|yul,mon,mtl,beauharnois
    ca-tor|Toronto|Toronto||43.7|-79.4|yyz
    ca-van|Vancouver|Vancouver||49.2|-123.1|yvr
    ca-xab|?Alberta|?Alberta||51.0|-114.1|
    ca-xbc|British Columbia|Colombie-Britannique||49.2|-123.1|
    ca-xmb|Manitoba|Manitoba||49.9|-97.2|
    ca-xnb|New Brunswick|Nouveau-Brunswick||46.1|-64.8|
    ca-xnl|Newfoundland|Terre-Neuve||47.6|-52.7|
    ca-xns|Nova Scotia|Nouvelle-Écosse||44.7|-63.6|
    ca-xon|Ontario|Ontario||43.7|-79.4|
    ca-xqc|Quebec|Québec||45.5|-73.6|
    ca-xsk|Saskatchewan|Saskatchewan||50.5|-104.6|
    ca-yeg|Edmonton|Edmonton||53.6|-113.5|
    ca-yhz|Halifax|Halifax||44.7|-63.6|
    ca-yow|Ottawa|Ottawa||45.4|-75.7|
    ca-yqb|Quebec City|Ville de Québec||46.8|-71.4|
    ca-yqr|?Regina|?Regina||50.5|-104.6|
    ca-ywg|Winnipeg|Winnipeg||49.9|-97.2|
    ca-yxe|Saskatoon|Saskatoon||52.2|-106.7|
    ca-yyc|Calgary|Calgary||51.0|-114.1|cgy
    ca-yyj|?Victoria|?Victoria||48.4|-123.4|
    cd-fih|Kinshasa|Kinshasa||-4.3|15.3|
    ch-brn|Bern|Berne||46.9|7.5|
    ch-bsl|Basel|Bâle||47.6|7.6|
    ch-gva|Geneva|Genève||46.2|6.1|geneve,genf,gen
    ch-lug|Lugano|Lugano||46.0|9.0|
    ch-zrh|Zurich|Zurich||47.4|8.6|zur
    ci-abj|Abidjan|Abidjan||5.3|-4.0|
    cl-kna|Vina del Mar|Viña del Mar||-33.0|-71.5|
    cl-scl|?Santiago|?Santiago||-33.4|-70.7|san
    cn-can|Guangzhou|Canton||23.1|113.3|
    cn-ctu|Chengdu|Chengdu||30.7|104.1|
    cn-pek|Beijing|Pékin||39.9|116.4|bjs
    cn-sha|Shanghai|Shanghai||31.2|121.4|pvg
    cn-szx|Shenzhen|Shenzhen||22.6|114.1|
    co-bog|Bogota|Bogota||4.6|-74.1|
    co-mde|Medellin|Medellín||6.3|-75.6|
    cr-sjo|San Jose|San José||9.9|-84.1|sjn
    cu-hav|Havana|La Havane||23.1|-82.4|
    cy-lca|Larnaca|Larnaca||34.9|33.6|
    cy-lim|Limassol|Limassol||34.7|33.0|
    cy-nic|Nicosia|Nicosie||35.2|33.4|
    cz-brq|Brno|Brno||49.2|16.6|
    cz-prg|Prague|Prague||50.1|14.5|praha,pra
    de-ber|Berlin|Berlin||52.5|13.4|
    de-bre|Bremen|Brême||53.1|8.8|
    de-cgn|?Cologne|?Cologne||50.9|6.9|koln
    de-dus|Dusseldorf|Dusseldorf||51.2|6.8|duesseldorf
    de-erf|Erfurt|Erfurt||51.0|11.0|
    de-fks|Falkenstein|Falkenstein||50.5|12.4|
    de-fra|Frankfurt|Francfort||50.1|8.7|frankfurt am main,ffm
    de-haj|Hanover|Hanovre||52.4|9.7|hannover
    de-ham|Hamburg|Hambourg||53.6|10.0|
    de-lej|Leipzig|Leipzig||51.3|12.4|
    de-lim|Limburg|Limbourg||50.4|8.1|
    de-muc|Munich|Munich||48.1|11.6|munchen,muenchen,mun
    de-nue|Nuremberg|Nuremberg||49.4|11.1|nurnberg,nuernberg,nbg
    de-str|Stuttgart|Stuttgart||48.8|9.2|
    dk-aar|Aarhus|Aarhus||56.2|10.2|
    dk-cph|Copenhagen|Copenhague||55.7|12.6|kobenhavn
    do-sdq|Santo Domingo|Saint-Domingue||18.5|-69.9|
    dz-alg|Algiers|Alger||36.8|3.0|
    ec-gye|Guayaquil|Guayaquil||-2.2|-79.9|
    ec-uio|Quito|Quito||-0.2|-78.5|
    ee-tll|Tallinn|Tallinn||59.4|24.8|
    eg-cai|Cairo|Le Caire||30.1|31.2|
    es-agp|Malaga|Malaga||36.7|-4.4|
    es-alc|Alicante|Alicante||38.4|-0.5|
    es-bcn|Barcelona|Barcelone||41.4|2.2|
    es-bio|Bilbao|Bilbao||43.2|-2.9|
    es-mad|Madrid|Madrid||40.4|-3.7|
    es-svq|Seville|Séville||37.4|-6.0|sevilla
    es-vlc|?Valencia|?Valence||39.5|-0.4|
    et-add|Addis Ababa|Addis-Abeba||9.0|38.7|
    fi-hel|Helsinki|Helsinki||60.2|24.9|
    fi-oul|Oulu|Oulu||65.0|25.5|
    fj-nan|Nadi|Nadi||-17.8|177.4|
    fj-suv|Suva|Suva||-18.1|178.4|
    fr-bod|Bordeaux|Bordeaux||44.8|-0.6|
    fr-cqf|Calais|Calais||51.0|1.8|
    fr-gra|Gravelines|Gravelines||51.0|2.1|
    fr-lil|Lille|Lille||50.7|3.1|
    fr-lys|Lyon|Lyon||45.8|4.8|lyo
    fr-mpl|Montpellier|Montpellier||43.6|3.9|
    fr-mrs|Marseille|Marseille||43.3|5.4|marseilles
    fr-nce|?Nice|?Nice||43.7|7.3|
    fr-nte|Nantes|Nantes||47.2|-1.6|
    fr-par|Paris|Paris||48.9|2.3|cdg
    fr-rnx|Roubaix|Roubaix||50.7|3.2|rbx
    fr-sxb|Strasbourg|Strasbourg||48.6|7.8|sbg
    fr-tls|Toulouse|Toulouse||43.6|1.4|
    gb-bfs|Belfast|Belfast||54.6|-6.0|
    gb-bhx|Birmingham|Birmingham||52.5|-1.9|
    gb-brs|Bristol|Bristol||51.4|-2.6|
    gb-cov|Coventry|Coventry||52.4|-1.5|cvt
    gb-cwl|Cardiff|Cardiff||51.5|-3.2|
    gb-edi|Edinburgh|Édimbourg||55.9|-3.2|
    gb-eri|Erith|Erith||51.5|0.2|
    gb-glw|Glasgow|Glasgow||55.9|-4.3|gla
    gb-lba|Leeds|Leeds||53.8|-1.6|
    gb-lon|London|Londres||51.5|-0.1|lhr,ldn,docklands
    gb-lpl|Liverpool|Liverpool||53.4|-2.9|
    gb-mai|Maidenhead|Maidenhead||51.5|-0.7|
    gb-mnc|Manchester|Manchester||53.5|-2.2|man
    gb-ncl|Newcastle|Newcastle||55.0|-1.6|
    gb-sou|Southampton|Southampton||50.9|-1.4|
    ge-tbs|Tbilisi|Tbilissi||41.7|44.8|
    gh-acc|Accra|Accra||5.6|-0.2|
    gi-gib|Gibraltar|Gibraltar||36.1|-5.4|
    gl-goh|Nuuk|Nuuk||64.2|-51.7|
    gr-ath|Athens|Athènes||38.0|23.7|athina
    gr-skg|Thessaloniki|Thessalonique||40.7|22.9|
    gt-gua|Guatemala City|Guatemala||14.6|-90.5|
    gu-gum|Hagatna|Hagåtña||13.5|144.8|
    hk-hkg|Hong Kong|Hong Kong||22.3|114.2|
    hn-tgu|Tegucigalpa|Tegucigalpa||14.1|-87.2|
    hr-zag|Zagreb|Zagreb||45.8|16.0|
    ht-pap|Port-au-Prince|Port-au-Prince||18.5|-72.3|
    hu-bud|Budapest|Budapest||47.5|19.1|
    id-dps|Denpasar|Denpasar||-8.7|115.2|
    id-jpu|Jakarta|Jakarta||-6.2|106.9|jak,cgk
    ie-dub|Dublin|Dublin||53.4|-6.3|
    ie-ork|?Cork|?Cork||51.9|-8.5|
    il-hfa|Haifa|Haïfa||32.8|35.0|
    il-hln|Holon|Holon||32.0|34.8|
    il-jrs|Jerusalem|Jérusalem||31.8|35.2|
    il-ptk|Petah Tikva|Petah Tikva||32.1|34.9|
    il-tlv|Tel Aviv|Tel-Aviv||32.1|34.8|tel aviv yafo
    im-iom|?Douglas|?Douglas||54.2|-4.5|
    in-blr|Bangalore|Bangalore||13.2|77.7|bengaluru
    in-bom|Mumbai|Mumbai||19.0|72.9|mum
    in-ccu|Kolkata|Calcutta||22.5|88.3|
    in-del|Delhi|Delhi||28.7|77.2|new delhi
    in-hyd|Hyderabad|Hyderabad||17.4|78.5|
    in-maa|Chennai|Chennai||13.1|80.3|
    in-pnq|Pune|Pune||18.5|73.8|
    iq-bgw|Baghdad|Bagdad||33.3|44.4|
    ir-thr|Tehran|Téhéran||35.7|51.4|
    is-rkv|Reykjavik|Reykjavik||64.2|-22.0|kef,rey
    it-bgy|Bergamo|Bergame||45.7|9.7|
    it-blq|Bologna|Bologne||44.5|11.3|
    it-flr|?Florence|?Florence||43.8|11.2|firenze
    it-goa|?Genoa|?Gênes||44.4|8.9|genova
    it-mil|?Milan|?Milan||45.5|9.2|milano,mxp,assago
    it-nap|Naples|Naples||40.8|14.2|napoli
    it-pmo|Palermo|Palerme||38.1|13.4|
    it-psa|?Pisa|?Pise||43.7|10.4|
    it-qcs|Cosenza|Cosenza||39.3|16.3|
    it-rom|Rome|Rome||41.9|12.5|roma,fco
    it-trn|Turin|Turin||45.1|7.7|torino
    it-vce|Venice|Venise||45.4|12.3|venezia
    je-jer|Saint Helier|Saint-Hélier||49.2|-2.1|
    jm-kin|?Kingston|?Kingston||18.0|-76.8|
    jm-mbj|Montego Bay|Montego Bay||18.5|-77.9|
    jo-amm|Amman|Amman||32.0|35.9|
    jp-fuk|Fukuoka|Fukuoka||33.6|130.4|
    jp-kaw|Kawasaki|?Kawasaki||35.5|139.7|
    jp-ngo|Nagoya|Nagoya||35.2|136.9|
    jp-osa|Osaka|Osaka||34.7|135.5|kix
    jp-spk|Sapporo|Sapporo||43.1|141.3|cts
    jp-tyo|Tokyo|Tokyo||35.7|139.8|tok,nrt,hnd
    ke-nbo|Nairobi|Nairobi||-1.3|36.8|
    kg-fru|Bishkek|Bichkek||42.9|74.6|
    kh-pnh|Phnom Penh|Phnom Penh||11.6|104.9|
    kr-pus|Busan|Busan||35.1|129.0|
    kr-sel|Seoul|Séoul||37.6|127.0|seo,icn
    kw-kwi|Kuwait City|Koweït||29.4|48.0|
    ky-gcm|George Town|George Town||19.3|-81.3|
    kz-ala|Almaty|Almaty||43.3|76.9|
    kz-ast|Astana|Astana||51.2|71.4|nqz,nur sultan
    kz-ura|?Oral|?Oral||51.2|51.4|uralsk
    la-vte|Vientiane|Vientiane||18.0|102.6|
    lb-bey|Beirut|Beyrouth||33.9|35.5|
    li-qvu|Vaduz|Vaduz||47.1|9.5|
    lk-cmb|?Colombo|?Colombo||6.9|79.9|
    lt-kun|Kaunas|Kaunas||55.0|23.9|
    lt-sqq|Siauliai|Šiauliai||55.9|23.3|
    lt-vno|Vilnius|Vilnius||54.7|25.3|
    lu-lux|Luxembourg|Luxembourg||49.6|6.1|ste,luxemburg,steinsel
    lv-rix|Riga|Riga||57.0|24.1|rig
    ly-tip|Tripoli|Tripoli||32.9|13.2|
    ma-cas|Casablanca|Casablanca||33.6|-7.6|cmn
    ma-rab|Rabat|?Rabat||34.0|-6.8|rba
    mc-mcm|Monaco|Monaco||43.7|7.4|monte carlo
    md-kiv|Chisinau|Chișinău||47.0|28.9|chi
    me-tgd|Podgorica|Podgorica||42.5|19.3|
    mg-tnr|Antananarivo|Antananarivo||-18.9|47.5|
    mk-skp|Skopje|Skopje||42.0|21.4|
    mm-nyt|Naypyidaw|Naypyidaw||19.8|96.1|
    mm-rgn|Yangon|Rangoun||16.8|96.2|
    mn-uln|Ulaanbaatar|Oulan-Bator||47.9|106.9|ulan bator
    mo-mfm|Macao|Macao||22.1|113.6|macau,taipa
    mt-mla|Valletta|La Valette||35.9|14.5|
    mu-plu|Port Louis|Port-Louis||-20.2|57.5|
    mv-mle|?Male|?Malé||4.2|73.5|
    mx-gdl|Guadalajara|Guadalajara||20.7|-103.3|
    mx-mex|Mexico City|Mexico||19.4|-99.1|ciudad de mexico,mxc,cdmx
    mx-mty|Monterrey|Monterrey||25.7|-100.3|
    mx-mzt|Mazatlan|Mazatlán||23.2|-106.4|
    mx-qro|Queretaro|Querétaro||20.6|-100.4|santiago de queretaro
    my-jhb|Johor Bahru|Johor Bahru||1.5|103.7|
    my-kul|Kuala Lumpur|Kuala Lumpur||3.1|101.7|
    mz-mpm|Maputo|Maputo||-26.0|32.6|
    na-wdh|Windhoek|Windhoek||-22.6|17.1|
    nc-nou|Noumea|Nouméa||-22.3|166.4|
    ng-abv|Abuja|Abuja||9.1|7.5|
    ng-los|Lagos|Lagos||6.5|3.4|lag
    ni-mga|Managua|Managua||12.2|-86.3|
    nl-alb|Alblasserdam|Alblasserdam||51.9|4.7|
    nl-ams|Amsterdam|Amsterdam||52.4|4.9|
    nl-ein|Eindhoven|Eindhoven||51.4|5.5|
    nl-hag|The Hague|La Haye||52.1|4.3|den haag,thehague
    nl-naa|Naaldwijk|Naaldwijk||52.0|4.2|
    nl-rtm|Rotterdam|Rotterdam||51.9|4.5|
    no-bgo|Bergen|Bergen||60.4|5.3|
    no-lyr|Longyearbyen|Longyearbyen||78.2|15.6|
    no-osl|Oslo|Oslo||59.9|10.8|
    no-svg|Stavanger|Stavanger||59.0|5.7|
    no-trd|Trondheim|Trondheim||63.4|10.4|
    np-ktm|Kathmandu|Katmandou||27.7|85.3|
    nz-akl|Auckland|Auckland||-36.8|174.8|
    nz-chc|Christchurch|Christchurch||-43.5|172.6|
    nz-wlg|?Wellington|?Wellington||-41.3|174.8|
    om-mct|Muscat|Mascate||23.6|58.6|
    om-sll|Salalah|Salalah||17.0|54.1|
    pa-pty|Panama City|Panama||9.0|-79.5|pac
    pe-lim|Lima|Lima||-12.0|-77.0|
    pg-pom|Port Moresby|Port Moresby||-9.5|147.2|
    ph-ceb|Cebu|Cebu||10.3|123.9|
    ph-mnl|Manila|Manille||14.6|121.0|
    pk-isb|Islamabad|Islamabad||33.7|73.2|
    pk-khi|Karachi|Karachi||24.9|67.0|
    pk-lhe|Lahore|Lahore||31.6|74.3|
    pl-gdn|Gdansk|Gdańsk||54.4|18.6|
    pl-krk|Krakow|Cracovie||50.1|20.0|cracow
    pl-trn|Torun|Toruń||53.0|18.6|
    pl-waw|Warsaw|Varsovie||52.2|21.0|warszawa,war
    pl-wro|Wroclaw|Wrocław||51.1|17.0|
    pr-sju|San Juan|San Juan||18.4|-66.1|
    pt-lei|Leiria|Leiria||39.7|-8.8|
    pt-lis|Lisbon|Lisbonne||38.7|-9.1|lisboa
    pt-opo|?Porto|?Porto||41.2|-8.6|
    py-asu|Asuncion|Asuncion||-25.3|-57.6|
    qa-doh|Doha|Doha||25.3|51.5|
    re-run|Saint-Denis|Saint-Denis||-20.9|55.5|
    ro-buh|Bucharest|Bucarest||44.4|26.1|buc,otp,bucuresti
    rs-beg|Belgrade|Belgrade||44.8|20.5|beograd
    ru-kja|Krasnoyarsk|Krasnoïarsk||56.0|92.9|
    ru-led|Saint Petersburg|Saint-Pétersbourg||59.8|30.3|st petersburg,stpetersburg
    ru-mow|Moscow|Moscou||55.8|37.6|moskva,mos
    ru-ovb|Novosibirsk|Novossibirsk||55.0|83.0|
    rw-kgl|Kigali|Kigali||-2.0|30.1|
    sa-jed|Jeddah|Djeddah||21.5|39.2|
    sa-ruh|Riyadh|Riyad||24.6|46.8|
    sd-krt|Khartoum|Khartoum||15.6|32.5|
    se-got|Gothenburg|Göteborg||57.7|12.0|gbg
    se-had|Halmstad|Halmstad||56.7|12.9|
    se-mma|Malmö|Malmö||55.6|13.0|malmoe,mmx
    se-sdl|Sundsvall|Sundsvall||62.4|17.3|
    se-sto|Stockholm|Stockholm||59.3|18.1|arn,kista,nacka
    se-upp|Uppsala|Uppsala||59.9|17.6|
    sg-sin|Singapore|Singapour||1.3|103.9|sng,jurong
    si-lju|Ljubljana|Ljubljana||46.1|14.5|
    sk-bts|Bratislava|Bratislava||48.1|17.1|
    sm-sai|San Marino|Saint-Marin||43.9|12.5|
    sn-dkr|Dakar|Dakar||14.7|-17.5|
    sr-pbm|Paramaribo|Paramaribo||5.8|-55.2|
    sv-sal|San Salvador|San Salvador||13.7|-89.2|
    sy-dam|Damascus|Damas||33.5|36.3|
    th-bkk|Bangkok|Bangkok||13.8|100.5|
    tj-dyu|Dushanbe|Douchanbé||38.6|68.8|
    tm-asb|Ashgabat|Achgabat||37.9|58.4|
    tn-tun|Tunis|Tunis||36.8|10.2|
    tr-ank|Ankara|Ankara||39.9|32.9|esb
    tr-ayt|Antalya|Antalya||36.9|30.7|
    tr-bur|Bursa|Bursa||40.2|29.1|
    tr-ist|Istanbul|Istanbul||41.0|29.0|
    tr-izm|Izmir|Izmir||38.4|27.1|adb
    tt-pos|Port of Spain|Port-d’Espagne||10.7|-61.5|
    tw-tpe|Taipei|Taipei||25.0|121.6|tai
    tw-txg|Taichung|Taichung||24.2|120.7|taichung city
    tz-dar|Dar es Salaam|Dar es Salaam||-6.8|39.3|
    ua-hrk|Kharkiv|Kharkiv||50.0|36.2|
    ua-iev|Kyiv|Kyiv||50.5|30.5|kiev,kyyiv,kbp
    ua-lwo|Lviv|Lviv||49.8|24.0|
    ua-nlv|Mykolaiv|Mykolaïv||47.1|31.9|nikolaev
    ua-ods|Odesa|Odessa||46.5|30.7|odessa
    ug-ebb|Kampala|Kampala||0.3|32.6|kla
    us-abq|Albuquerque|Albuquerque|NM|35.1|-106.6|
    us-anc|Anchorage|Anchorage|AK|61.2|-149.9|
    us-atl|Atlanta|Atlanta|GA|33.8|-84.4|
    us-aus|?Austin|?Austin|TX|30.3|-97.7|
    us-avl|Asheville|Asheville|NC|35.6|-82.6|
    us-bdn|?Bend|?Bend|OR|44.1|-121.3|
    us-bhm|Birmingham|Birmingham|AL|33.5|-86.8|
    us-bil|Billings|Billings|MT|45.8|-108.5|
    us-bna|Nashville|Nashville|TN|36.2|-86.8|
    us-boi|Boise|Boise|ID|43.6|-116.2|
    us-bos|Boston|Boston|MA|42.4|-71.1|
    us-btv|Burlington|Burlington|VT|44.5|-73.2|
    us-buf|?Buffalo|?Buffalo|NY|42.9|-78.9|
    us-bwi|Baltimore|Baltimore|MD|39.3|-76.6|
    us-cae|?Columbia|?Columbia|SC|34.0|-80.9|
    us-chi|Chicago|Chicago|IL|41.9|-87.6|ord
    us-cle|Cleveland|Cleveland|OH|41.5|-81.7|
    us-clt|?Charlotte|?Charlotte|NC|35.2|-80.8|
    us-cmh|?Columbus|?Columbus|OH|40.0|-83.0|
    us-cvg|Cincinnati|Cincinnati|OH|39.2|-84.5|
    us-cys|Cheyenne|Cheyenne|WY|41.1|-104.8|
    us-dal|?Dallas|?Dallas|TX|32.9|-97.0|dfw
    us-dbq|Dubuque|Dubuque|IA|42.5|-90.7|
    us-den|?Denver|?Denver|CO|39.7|-105.0|
    us-det|Detroit|Detroit|MI|42.3|-83.0|dtw
    us-dsm|Des Moines|Des Moines|IA|41.6|-93.6|
    us-ewr|Newark|Newark|NJ|40.7|-74.2|
    us-far|Fargo|Fargo|ND|46.9|-96.8|
    us-fmt|Fremont|Fremont|CA|37.5|-122.0|
    us-fsd|Sioux Falls|Sioux Falls|SD|43.5|-96.7|
    us-gfk|Grand Forks|Grand Forks|ND|47.9|-97.0|
    us-hnl|Honolulu|Honolulu|HI|21.3|-157.9|
    us-hou|?Houston|?Houston|TX|29.7|-95.4|iah
    us-ict|Wichita|Wichita|KS|37.7|-97.3|
    us-ida|Idaho Falls|Idaho Falls|ID|43.5|-112.0|
    us-ilg|Wilmington|Wilmington|DE|39.7|-75.5|
    us-ind|Indianapolis|Indianapolis|IN|39.8|-86.2|
    us-jan|?Jackson|?Jackson|MS|32.3|-90.2|
    us-jax|Jacksonville|Jacksonville|FL|30.3|-81.7|
    us-lan|Lansing|Lansing|MI|42.7|-84.5|
    us-las|Las Vegas|Las Vegas|NV|36.2|-115.2|
    us-lax|Los Angeles|Los Angeles|CA|34.1|-118.2|
    us-lit|Little Rock|Little Rock|AR|34.7|-92.3|
    us-ltm|Latham|Latham|NY|42.7|-73.8|
    us-mem|Memphis|Memphis|TN|35.1|-90.0|
    us-mgm|Montgomery|Montgomery|AL|32.4|-86.3|
    us-mht|Manchester|Manchester|NH|43.0|-71.5|
    us-mia|Miami|Miami|FL|25.8|-80.2|
    us-mkc|Kansas City|Kansas City|MO|39.1|-94.6|kan,mci
    us-mke|Milwaukee|Milwaukee|WI|43.1|-87.9|
    us-msn|?Madison|?Madison|WI|43.1|-89.4|
    us-msp|Minneapolis|Minneapolis|MN|45.0|-93.3|
    us-msy|New Orleans|La Nouvelle-Orléans|LA|30.0|-90.0|
    us-nyc|New York|New York|NY|40.7|-73.9|jfk,new york city,nouvelle york,manhattan
    us-okc|Oklahoma City|Oklahoma City|OK|35.5|-97.6|
    us-oma|Omaha|Omaha|NE|41.2|-96.0|
    us-orf|Norfolk|Norfolk|VA|36.8|-76.3|
    us-orl|?Orlando|?Orlando|FL|28.5|-81.4|mco
    us-pdx|Portland|Portland|OR|45.5|-122.9|
    us-phl|Philadelphia|Philadelphie|PA|40.0|-75.2|
    us-phx|?Phoenix|?Phoenix|AZ|33.4|-112.1|
    us-pit|Pittsburgh|Pittsburgh|PA|40.4|-80.0|
    us-pvd|?Providence|?Providence|RI|41.8|-71.4|
    us-pwm|Portland|Portland|ME|43.7|-70.2|
    us-qas|Ashburn|Ashburn|VA|39.0|-77.5|ash,iad
    us-rag|Raleigh|Raleigh|NC|35.8|-78.6|rdu
    us-ric|Richmond|Richmond|VA|37.6|-77.5|
    us-roc|Rochester|Rochester|NY|43.2|-77.6|
    us-san|San Diego|San Diego|CA|32.8|-117.2|
    us-sat|San Antonio|San Antonio|TX|29.5|-98.5|
    us-sbn|South Bend|South Bend|IN|41.7|-86.3|
    us-sdf|Louisville|Louisville|KY|38.2|-85.8|
    us-sea|Seattle|Seattle|WA|47.6|-122.3|
    us-sfo|San Francisco|San Francisco|CA|37.7|-122.4|
    us-sjc|San Jose|San Jose|CA|37.3|-121.9|silicon valley
    us-slc|Salt Lake City|Salt Lake City|UT|40.8|-111.9|
    us-smf|Sacramento|Sacramento|CA|38.6|-121.5|
    us-snc|Santa Clara|Santa Clara|CA|37.4|-122.0|
    us-stl|Saint Louis|Saint-Louis|MO|38.7|-90.4|st louis,stlouis
    us-tpa|Tampa|Tampa|FL|27.9|-82.5|
    us-tus|Tucson|Tucson|AZ|32.2|-110.9|
    us-txc|McAllen|McAllen|TX|26.2|-98.2|
    us-uyk|Secaucus|Secaucus|NJ|40.8|-74.1|
    us-was|Washington DC|Washington||38.9|-77.0|washington,washingtondc,dca
    us-xak|Alaska|Alaska||61.2|-149.9|
    us-xal|Alabama|Alabama||33.5|-86.8|
    us-xar|Arkansas|Arkansas||34.7|-92.3|
    us-xaz|Arizona|Arizona||33.4|-112.1|
    us-xca|California|Californie||34.1|-118.2|
    us-xco|Colorado|Colorado||39.7|-105.0|
    us-xct|Connecticut|Connecticut||41.8|-72.7|
    us-xde|Delaware|Delaware||39.7|-75.5|
    us-xfl|Florida|Floride||25.8|-80.2|
    us-xga|?Georgia|?Géorgie||33.8|-84.4|
    us-xhi|Hawaii|Hawaï||21.3|-157.9|
    us-xia|Iowa|Iowa||41.6|-93.6|
    us-xid|Idaho|Idaho||43.6|-116.2|
    us-xil|Illinois|Illinois||41.9|-87.6|
    us-xin|Indiana|Indiana||39.8|-86.2|
    us-xks|Kansas|Kansas||37.7|-97.3|
    us-xky|Kentucky|Kentucky||38.2|-85.8|
    us-xla|Louisiana|Louisiane||30.0|-90.0|
    us-xma|Massachusetts|Massachusetts||42.4|-71.1|
    us-xmd|Maryland|Maryland||39.3|-76.6|
    us-xme|Maine|Maine||43.7|-70.2|
    us-xmi|Michigan|Michigan||42.3|-83.0|
    us-xmn|Minnesota|Minnesota||45.0|-93.3|
    us-xmo|Missouri|Missouri||39.1|-94.6|
    us-xms|Mississippi|Mississippi||32.3|-90.2|
    us-xmt|?Montana|?Montana||45.8|-108.5|
    us-xnc|North Carolina|Caroline du Nord||35.8|-78.6|
    us-xnd|North Dakota|Dakota du Nord||46.9|-96.8|
    us-xne|Nebraska|Nebraska||41.2|-96.0|
    us-xnh|New Hampshire|New Hampshire||43.0|-71.5|
    us-xnj|New Jersey|New Jersey||40.8|-74.1|
    us-xnm|New Mexico|Nouveau-Mexique||35.1|-106.6|
    us-xnv|Nevada|Nevada||36.2|-115.2|
    us-xoh|Ohio|Ohio||40.0|-83.0|
    us-xok|Oklahoma|Oklahoma||35.5|-97.6|
    us-xor|Oregon|Oregon||45.5|-122.9|
    us-xpa|Pennsylvania|Pennsylvanie||40.0|-75.2|
    us-xri|Rhode Island|Rhode Island||41.8|-71.4|
    us-xsc|South Carolina|Caroline du Sud||34.0|-80.9|
    us-xsd|South Dakota|Dakota du Sud||43.5|-96.7|
    us-xtn|Tennessee|Tennessee||36.2|-86.8|
    us-xtx|Texas|Texas||32.9|-97.0|
    us-xut|Utah|Utah||40.8|-111.9|
    us-xva|?Virginia|?Virginie||39.0|-77.5|
    us-xvt|Vermont|Vermont||44.5|-73.2|
    us-xwa|?Washington|?Washington||47.6|-122.3|
    us-xwi|Wisconsin|Wisconsin||43.1|-87.9|
    us-xwv|West Virginia|Virginie-Occidentale||38.4|-81.6|
    us-xwy|Wyoming|Wyoming||41.1|-104.8|
    uy-mvd|Montevideo|Montevideo||-34.9|-56.2|
    uz-skd|Samarkand|Samarcande||39.7|66.9|
    uz-tas|Tashkent|Tachkent||41.3|69.3|
    ve-ccs|Caracas|Caracas||10.5|-66.9|car
    vn-han|Hanoi|Hanoï||21.0|105.8|
    vn-sgn|Ho Chi Minh City|Hô Chi Minh-Ville||10.8|106.7|hcm,ho chi minh,saigon
    ye-sah|Sanaa|Sanaa||15.4|44.2|
    za-cpt|Cape Town|Le Cap||-33.9|18.4|
    za-dur|Durban|Durban||-29.9|31.0|
    za-jnb|Johannesburg|Johannesburg||-26.2|28.0|
    zm-lun|Lusaka|Lusaka||-15.4|28.3|
    zw-hre|Harare|Harare||-17.8|31.0|
    """

/// country, its short name for a state, code
let stateText = """
    us al us-xal
    us ak us-xak
    us az us-xaz
    us ar us-xar
    us ca us-xca
    us co us-xco
    us ct us-xct
    us de us-xde
    us fl us-xfl
    us ga us-xga
    us hi us-xhi
    us id us-xid
    us il us-xil
    us in us-xin
    us ia us-xia
    us ks us-xks
    us ky us-xky
    us me us-xme
    us md us-xmd
    us ma us-xma
    us mi us-xmi
    us mn us-xmn
    us ms us-xms
    us mo us-xmo
    us mt us-xmt
    us ne us-xne
    us nv us-xnv
    us nh us-xnh
    us nj us-xnj
    us nm us-xnm
    us nc us-xnc
    us nd us-xnd
    us oh us-xoh
    us ok us-xok
    us or us-xor
    us pa us-xpa
    us ri us-xri
    us sc us-xsc
    us sd us-xsd
    us tn us-xtn
    us tx us-xtx
    us ut us-xut
    us vt us-xvt
    us va us-xva
    us wa us-xwa
    us wv us-xwv
    us wi us-xwi
    us wy us-xwy
    ca ab ca-xab
    ca bc ca-xbc
    ca mb ca-xmb
    ca nb ca-xnb
    ca nl ca-xnl
    ca ns ca-xns
    ca on ca-xon
    ca qc ca-xqc
    ca sk ca-xsk
    au nsw au-xns
    au qld au-xqd
    au sa au-xsa
    au vic au-xvc
    au wa au-xwa
    us ny us-nyc
    us dc us-was
    """

/// code|English|French|latitude|longitude|main city|other names
let countryText = """
    ad|Andorra|Andorre|42.5|1.5|ad-alv|
    ae|United Arab Emirates|Émirats arabes unis|25.2|55.3|ae-dxb|uae,emirates,emirats
    af|Afghanistan|Afghanistan|34.5|69.2|af-kbl|
    ag|Antigua and Barbuda|Antigua-et-Barbuda|17.1|-61.8||antigua
    ai|Anguilla|Anguilla|18.2|-63.1||
    al|Albania|Albanie|41.3|19.8|al-tia|
    am|Armenia|Arménie|40.2|44.5|am-evn|
    ao|Angola|Angola|-8.8|13.2|ao-lad|
    aq|Antarctica|Antarctique|-77.8|166.7||
    ar|Argentina|Argentine|-34.5|-58.7|ar-bue|
    as|American Samoa|Samoa américaines|-14.3|-170.7||
    at|Austria|Autriche|48.2|16.4|at-vie|osterreich
    au|Australia|Australie|-33.9|151.2|au-syd|
    aw|Aruba|Aruba|12.5|-70.0||
    ax|Åland Islands|Îles Åland|60.1|19.9||aland
    az|Azerbaijan|Azerbaïdjan|40.4|49.9|az-bak|
    ba|Bosnia and Herzegovina|Bosnie-Herzégovine|43.9|18.4|ba-sjj|bosnia,bosnie,bosnia herzegovina
    bb|Barbados|Barbade|13.1|-59.6||
    bd|Bangladesh|Bangladesh|23.7|90.4|bd-dac|
    be|Belgium|Belgique|50.8|4.3|be-bru|
    bf|Burkina Faso|Burkina Faso|12.4|-1.5||
    bg|Bulgaria|Bulgarie|42.7|23.3|bg-sof|
    bh|Bahrain|Bahreïn|26.2|50.6|bh-bah|
    bi|Burundi|Burundi|-3.4|29.4||
    bj|Benin|Bénin|6.4|2.5||
    bl|Saint Barthelemy|Saint-Barthélemy|17.9|-62.8||
    bm|Bermuda|Bermudes|32.3|-64.8||
    bn|Brunei|Brunei|4.9|114.9|bn-bwn|brunei darussalam
    bo|Bolivia|Bolivie|-16.5|-68.2|bo-lpb|
    bq|Caribbean Netherlands|Pays-Bas caribéens|12.2|-68.3||bonaire
    br|Brazil|Brésil|-23.5|-46.6|br-sao|brasil
    bs|Bahamas|Bahamas|25.1|-77.4|bs-nas|the bahamas
    bt|Bhutan|Bhoutan|27.5|89.6|bt-pbh|
    bv|Bouvet Island|Île Bouvet|-54.4|3.4||
    bw|Botswana|Botswana|-24.6|25.9|bw-gbe|
    by|Belarus|Biélorussie|53.9|27.6|by-msq|
    bz|Belize|Belize|17.5|-88.2|bz-bze|
    ca|Canada|Canada|43.7|-79.4|ca-tor|
    cc|Cocos Islands|Îles Cocos|-12.2|96.8||cocos
    cd|DR Congo|RD Congo|-4.3|15.3|cd-fih|democratic republic of the congo,republique democratique du congo
    cf|Central African Republic|République centrafricaine|4.4|18.6||
    cg|Republic of the Congo|République du Congo|-4.3|15.3||
    ch|Switzerland|Suisse|47.4|8.6|ch-zrh|schweiz
    ci|Ivory Coast|Côte d’Ivoire|5.3|-4.0|ci-abj|
    ck|Cook Islands|Îles Cook|-21.2|-159.8||
    cl|Chile|Chili|-33.4|-70.7|cl-scl|
    cm|Cameroon|Cameroun|3.9|11.5||
    cn|China|Chine|31.2|121.4|cn-sha|
    co|Colombia|Colombie|4.6|-74.1|co-bog|
    cr|Costa Rica|Costa Rica|9.9|-84.1|cr-sjo|
    cu|Cuba|Cuba|23.1|-82.4|cu-hav|
    cv|Cape Verde|Cap-Vert|14.9|-23.5||cabo verde
    cw|Curaçao|Curaçao|12.1|-68.9||
    cx|Christmas Island|Île Christmas|-10.4|105.7||
    cy|Cyprus|Chypre|35.2|33.4|cy-nic|
    cz|Czechia|Tchéquie|50.1|14.5|cz-prg|czech republic,republique tcheque,czech
    de|Germany|Allemagne|50.1|8.7|de-fra|deutschland
    dj|Djibouti|Djibouti|11.6|43.1||
    dk|Denmark|Danemark|55.7|12.6|dk-cph|
    dm|Dominica|?Dominique|15.3|-61.4||
    do|Dominican Republic|République dominicaine|18.5|-69.9|do-sdq|
    dz|Algeria|Algérie|36.8|3.0|dz-alg|
    ec|Ecuador|Équateur|-2.2|-79.9|ec-gye|
    ee|Estonia|Estonie|59.4|24.8|ee-tll|
    eg|Egypt|Égypte|30.1|31.2|eg-cai|
    eh|Western Sahara|Sahara occidental|27.1|-13.2||
    er|Eritrea|Érythrée|15.3|38.9||
    es|Spain|Espagne|40.4|-3.7|es-mad|espana
    et|Ethiopia|Éthiopie|9.0|38.7|et-add|
    fi|Finland|Finlande|60.2|24.9|fi-hel|
    fj|Fiji|Fidji|-18.1|178.4|fj-suv|
    fk|Falkland Islands|Îles Malouines|-51.7|-57.9||falklands
    fm|Micronesia|Micronésie|6.9|158.2||
    fo|Faroe Islands|Îles Féroé|62.0|-6.8||
    fr|France|France|48.9|2.3|fr-par|
    ga|Gabon|Gabon|0.4|9.5||
    gb|United Kingdom|Royaume-Uni|51.5|-0.1|gb-lon|great britain,grande bretagne,england,angleterre,scotland,ecosse,northern ireland
    gd|Grenada|?Grenade|12.1|-61.7||
    ge|?Georgia|?Géorgie|41.7|44.8|ge-tbs|
    gf|French Guiana|Guyane française|4.9|-52.3||
    gg|Guernsey|Guernesey|49.5|-2.5||
    gh|Ghana|Ghana|5.6|-0.2|gh-acc|
    gi|Gibraltar|Gibraltar|36.1|-5.4|gi-gib|
    gl|Greenland|Groenland|64.2|-51.7|gl-goh|
    gm|Gambia|Gambie|13.5|-16.6||
    gn|Guinea|Guinée|9.5|-13.7||
    gp|Guadeloupe|Guadeloupe|16.2|-61.5||
    gq|Equatorial Guinea|Guinée équatoriale|3.8|8.8||
    gr|Greece|Grèce|38.0|23.7|gr-ath|
    gs|South Georgia|Géorgie du Sud|-54.3|-36.5||
    gt|Guatemala|Guatemala|14.6|-90.5|gt-gua|
    gu|Guam|Guam|13.5|144.8|gu-gum|
    gw|Guinea-Bissau|Guinée-Bissau|11.9|-15.6||
    gy|Guyana|Guyana|6.8|-58.2||
    hk|Hong Kong|Hong Kong|22.3|114.2|hk-hkg|香港
    hm|Heard and McDonald Islands|Îles Heard-et-MacDonald|-53.1|73.5||
    hn|Honduras|Honduras|14.1|-87.2|hn-tgu|
    hr|Croatia|Croatie|45.8|16.0|hr-zag|
    ht|Haiti|Haïti|18.5|-72.3|ht-pap|
    hu|Hungary|Hongrie|47.5|19.1|hu-bud|
    id|Indonesia|Indonésie|-6.2|106.9|id-jpu|印尼,印度尼西亚
    ie|Ireland|Irlande|53.4|-6.3|ie-dub|
    il|Israel|Israël|32.1|34.8|il-tlv|
    im|Isle of Man|Île de Man|54.2|-4.5|im-iom|
    in|India|Inde|19.0|72.9|in-bom|印度
    io|British Indian Ocean Territory|Territoire britannique de l’océan Indien|-7.3|72.4||
    iq|Iraq|Irak|33.3|44.4|iq-bgw|
    ir|Iran|Iran|35.7|51.4|ir-thr|
    is|Iceland|Islande|64.2|-22.0|is-rkv|
    it|Italy|Italie|45.5|9.2|it-mil|italia
    je|?Jersey|?Jersey|49.2|-2.1|je-jer|
    jm|Jamaica|Jamaïque|18.0|-76.8|jm-kin|
    jo|?Jordan|Jordanie|32.0|35.9|jo-amm|
    jp|Japan|Japon|35.7|139.8|jp-tyo|日本
    ke|Kenya|Kenya|-1.3|36.8|ke-nbo|
    kg|Kyrgyzstan|Kirghizistan|42.9|74.6|kg-fru|
    kh|Cambodia|Cambodge|11.6|104.9|kh-pnh|
    ki|Kiribati|Kiribati|1.4|173.0||
    km|Comoros|Comores|-11.7|43.2||
    kn|Saint Kitts and Nevis|Saint-Christophe-et-Niévès|17.3|-62.7||
    kp|North Korea|Corée du Nord|39.0|125.8||
    kr|South Korea|Corée du Sud|37.6|127.0|kr-sel|korea,coree,韩国,韓國
    kw|Kuwait|Koweït|29.4|48.0|kw-kwi|
    ky|Cayman Islands|Îles Caïmans|19.3|-81.3|ky-gcm|
    kz|Kazakhstan|Kazakhstan|43.3|76.9|kz-ala|
    la|Laos|Laos|18.0|102.6|la-vte|
    lb|Lebanon|Liban|33.9|35.5|lb-bey|
    lc|Saint Lucia|Sainte-Lucie|14.0|-61.0||
    li|Liechtenstein|Liechtenstein|47.1|9.5|li-qvu|
    lk|Sri Lanka|Sri Lanka|6.9|79.9|lk-cmb|
    lr|Liberia|Liberia|6.3|-10.8||
    ls|Lesotho|Lesotho|-29.3|27.5||
    lt|Lithuania|Lituanie|54.7|25.3|lt-vno|
    lu|Luxembourg|Luxembourg|49.6|6.1|lu-lux|
    lv|Latvia|Lettonie|57.0|24.1|lv-rix|
    ly|Libya|Libye|32.9|13.2|ly-tip|
    ma|Morocco|Maroc|33.6|-7.6|ma-cas|
    mc|Monaco|Monaco|43.7|7.4|mc-mcm|
    md|Moldova|Moldavie|47.0|28.9|md-kiv|
    me|Montenegro|Monténégro|42.5|19.3|me-tgd|
    mf|Saint Martin|?Saint-Martin|18.1|-63.1||
    mg|Madagascar|Madagascar|-18.9|47.5|mg-tnr|
    mh|Marshall Islands|Îles Marshall|7.1|171.4||
    mk|North Macedonia|Macédoine du Nord|42.0|21.4|mk-skp|macedonia,macedoine
    ml|Mali|Mali|12.7|-8.0||
    mm|Myanmar|Myanmar|16.8|96.2|mm-rgn|burma,birmanie
    mn|Mongolia|Mongolie|47.9|106.9|mn-uln|
    mo|Macao|Macao|22.1|113.6|mo-mfm|macau,澳门,澳門
    mp|Northern Mariana Islands|Îles Mariannes du Nord|15.2|145.8||
    mq|Martinique|?Martinique|14.6|-61.1||
    mr|Mauritania|Mauritanie|18.1|-16.0||
    ms|Montserrat|Montserrat|16.8|-62.2||
    mt|Malta|Malte|35.9|14.5|mt-mla|
    mu|Mauritius|?Maurice|-20.2|57.5|mu-plu|ile maurice
    mv|Maldives|Maldives|4.2|73.5|mv-mle|
    mw|Malawi|Malawi|-14.0|33.8||
    mx|Mexico|Mexique|19.4|-99.1|mx-mex|
    my|Malaysia|Malaisie|3.1|101.7|my-kul|马来西亚
    mz|Mozambique|Mozambique|-26.0|32.6|mz-mpm|
    na|Namibia|Namibie|-22.6|17.1|na-wdh|
    nc|New Caledonia|Nouvelle-Calédonie|-22.3|166.4|nc-nou|
    ne|Niger|Niger|13.5|2.1||
    nf|Norfolk Island|Île Norfolk|-29.0|168.0||
    ng|Nigeria|Nigeria|6.5|3.4|ng-los|
    ni|Nicaragua|Nicaragua|12.2|-86.3|ni-mga|
    nl|Netherlands|Pays-Bas|52.4|4.9|nl-ams|the netherlands,holland,hollande,荷兰
    no|Norway|Norvège|59.9|10.8|no-osl|
    np|Nepal|Népal|27.7|85.3|np-ktm|
    nr|Nauru|Nauru|-0.5|166.9||
    nu|Niue|Niue|-19.1|-169.9||
    nz|New Zealand|Nouvelle-Zélande|-36.8|174.8|nz-akl|
    om|Oman|Oman|23.6|58.6|om-mct|
    pa|Panama|Panama|9.0|-79.5|pa-pty|
    pe|Peru|Pérou|-12.0|-77.0|pe-lim|
    pf|French Polynesia|Polynésie française|-17.5|-149.6||tahiti
    pg|Papua New Guinea|Papouasie-Nouvelle-Guinée|-9.5|147.2|pg-pom|
    ph|Philippines|Philippines|14.6|121.0|ph-mnl|
    pk|Pakistan|Pakistan|24.9|67.0|pk-khi|
    pl|Poland|Pologne|52.2|21.0|pl-waw|
    pm|Saint Pierre and Miquelon|Saint-Pierre-et-Miquelon|46.8|-56.2||
    pn|Pitcairn Islands|Îles Pitcairn|-25.1|-130.1||pitcairn
    pr|Puerto Rico|Porto Rico|18.4|-66.1|pr-sju|
    ps|Palestine|Palestine|31.9|35.2||palestinian territories
    pt|Portugal|Portugal|38.7|-9.1|pt-lis|
    pw|Palau|Palaos|7.3|134.5||
    py|Paraguay|Paraguay|-25.3|-57.6|py-asu|
    qa|Qatar|Qatar|25.3|51.5|qa-doh|
    re|?Réunion|La Réunion|-20.9|55.5|re-run|
    ro|Romania|Roumanie|44.4|26.1|ro-buh|
    rs|Serbia|Serbie|44.8|20.5|rs-beg|
    ru|Russia|Russie|55.8|37.6|ru-mow|russian federation,俄罗斯
    rw|Rwanda|Rwanda|-2.0|30.1|rw-kgl|
    sa|Saudi Arabia|Arabie saoudite|24.6|46.8|sa-ruh|
    sb|Solomon Islands|Îles Salomon|-9.4|160.0||
    sc|Seychelles|Seychelles|-4.6|55.5||
    sd|Sudan|Soudan|15.6|32.5|sd-krt|
    se|Sweden|Suède|59.3|18.1|se-sto|
    sg|Singapore|Singapour|1.3|103.9|sg-sin|新加坡
    sh|Saint Helena|Sainte-Hélène|-15.9|-5.7||
    si|Slovenia|Slovénie|46.1|14.5|si-lju|
    sj|Svalbard|Svalbard|78.2|15.6|no-lyr|
    sk|Slovakia|Slovaquie|48.1|17.1|sk-bts|
    sl|Sierra Leone|Sierra Leone|8.5|-13.2||
    sm|San Marino|Saint-Marin|43.9|12.5|sm-sai|
    sn|Senegal|Sénégal|14.7|-17.5|sn-dkr|
    so|Somalia|Somalie|2.0|45.3||
    sr|Suriname|Suriname|5.8|-55.2|sr-pbm|
    ss|South Sudan|Soudan du Sud|4.8|31.6||
    st|Sao Tome and Principe|Sao Tomé-et-Principe|0.3|6.7||sao tome
    sv|El Salvador|?Salvador|13.7|-89.2|sv-sal|
    sx|Sint Maarten|Sint Maarten|18.0|-63.1||
    sy|Syria|Syrie|33.5|36.3|sy-dam|
    sz|Eswatini|Eswatini|-26.3|31.1||swaziland
    tc|Turks and Caicos Islands|Îles Turques-et-Caïques|21.8|-72.3||turks and caicos
    td|?Chad|Tchad|12.1|15.0||
    tf|French Southern Territories|Terres australes françaises|-49.4|70.2||
    tg|Togo|Togo|6.1|1.2||
    th|Thailand|Thaïlande|13.8|100.5|th-bkk|泰国
    tj|Tajikistan|Tadjikistan|38.6|68.8|tj-dyu|
    tk|Tokelau|Tokelau|-9.2|-171.8||
    tl|Timor-Leste|Timor oriental|-8.6|125.6||east timor
    tm|Turkmenistan|Turkménistan|37.9|58.4|tm-asb|
    tn|Tunisia|Tunisie|36.8|10.2|tn-tun|
    to|Tonga|Tonga|-21.1|-175.2||
    tr|Turkey|Turquie|41.0|29.0|tr-ist|turkiye,土耳其
    tt|Trinidad and Tobago|Trinité-et-Tobago|10.7|-61.5|tt-pos|trinidad
    tv|Tuvalu|Tuvalu|-8.5|179.2||
    tw|Taiwan|Taïwan|25.0|121.6|tw-tpe|台湾,台灣
    tz|Tanzania|Tanzanie|-6.8|39.3|tz-dar|
    ua|Ukraine|Ukraine|50.5|30.5|ua-iev|
    ug|Uganda|Ouganda|0.3|32.6|ug-ebb|
    um|US Outlying Islands|Îles mineures éloignées des États-Unis|19.3|166.6||
    us|United States|États-Unis|40.7|-73.9|us-nyc|usa,united states of america,美国,美國
    uy|Uruguay|Uruguay|-34.9|-56.2|uy-mvd|
    uz|Uzbekistan|Ouzbékistan|41.3|69.3|uz-tas|
    va|Vatican City|Vatican|41.9|12.5||vatican
    vc|Saint Vincent and the Grenadines|Saint-Vincent-et-les-Grenadines|13.2|-61.2||saint vincent
    ve|Venezuela|Venezuela|10.5|-66.9|ve-ccs|
    vg|British Virgin Islands|Îles Vierges britanniques|18.4|-64.6||tortola
    vi|US Virgin Islands|Îles Vierges des États-Unis|18.3|-64.9||
    vn|Vietnam|Viêt Nam|10.8|106.7|vn-sgn|越南
    vu|Vanuatu|Vanuatu|-17.7|168.3||
    wf|Wallis and Futuna|Wallis-et-Futuna|-13.3|-176.2||
    ws|Samoa|Samoa|-13.8|-171.8||
    xk|Kosovo|Kosovo|42.7|21.2||
    ye|Yemen|Yémen|15.4|44.2|ye-sah|
    yt|Mayotte|Mayotte|-12.8|45.2||
    za|South Africa|Afrique du Sud|-26.2|28.0|za-jnb|
    zm|Zambia|Zambie|-15.4|28.3|zm-lun|
    zw|Zimbabwe|Zimbabwe|-17.8|31.0|zw-hre|
    """

/// time zone|latitude|longitude
let zoneText = """
    Africa/Abidjan|5.3|-4.0
    Africa/Accra|5.6|-0.2
    Africa/Addis_Ababa|9.0|38.7
    Africa/Algiers|36.8|3.0
    Africa/Asmara|15.3|38.9
    Africa/Bamako|12.7|-8.0
    Africa/Bangui|4.4|18.6
    Africa/Banjul|13.3|-16.7
    Africa/Bissau|11.9|-15.6
    Africa/Blantyre|-14.0|33.8
    Africa/Brazzaville|-4.3|15.3
    Africa/Bujumbura|-3.4|29.4
    Africa/Cairo|30.1|31.2
    Africa/Casablanca|33.6|-7.6
    Africa/Ceuta|35.3|-3.0
    Africa/Conakry|9.5|-13.7
    Africa/Dakar|14.7|-17.5
    Africa/Dar_es_Salaam|-6.8|39.3
    Africa/Djibouti|11.6|43.1
    Africa/Douala|4.1|9.7
    Africa/El_Aaiun|27.1|-13.2
    Africa/Freetown|8.5|-13.2
    Africa/Gaborone|-24.6|25.9
    Africa/Harare|-17.8|31.0
    Africa/Johannesburg|-26.2|28.0
    Africa/Kampala|0.3|32.6
    Africa/Khartoum|15.6|32.5
    Africa/Kigali|-2.0|30.1
    Africa/Kinshasa|-4.3|15.3
    Africa/Lagos|12.0|8.5
    Africa/Libreville|0.4|9.5
    Africa/Lome|6.1|1.2
    Africa/Luanda|-8.8|13.2
    Africa/Lubumbashi|-11.7|27.5
    Africa/Lusaka|-15.4|28.3
    Africa/Malabo|1.9|9.8
    Africa/Maputo|-26.0|32.6
    Africa/Maseru|-29.3|27.5
    Africa/Mbabane|-26.5|31.4
    Africa/Mogadishu|2.1|45.4
    Africa/Monrovia|6.3|-10.8
    Africa/Nairobi|-1.3|36.8
    Africa/Ndjamena|12.1|15.0
    Africa/Niamey|13.5|2.1
    Africa/Nouakchott|18.1|-16.0
    Africa/Ouagadougou|12.4|-1.5
    Africa/Porto-Novo|6.4|2.5
    Africa/Tripoli|32.1|20.1
    Africa/Tunis|36.8|10.2
    Africa/Windhoek|-22.6|17.1
    America/Anchorage|59.1|-158.5
    America/Antigua|17.1|-61.9
    America/Araguaina|-10.2|-48.3
    America/Argentina/Buenos_Aires|-34.6|-58.4
    America/Argentina/Catamarca|-28.5|-65.8
    America/Argentina/Cordoba|-31.4|-64.2
    America/Argentina/Jujuy|-24.2|-65.3
    America/Argentina/La_Rioja|-29.4|-66.8
    America/Argentina/Mendoza|-32.9|-68.8
    America/Argentina/Rio_Gallegos|-51.6|-69.2
    America/Argentina/Salta|-24.8|-65.4
    America/Argentina/San_Juan|-31.6|-68.5
    America/Argentina/San_Luis|-33.3|-66.4
    America/Argentina/Tucuman|-26.8|-65.2
    America/Argentina/Ushuaia|-54.8|-68.3
    America/Asuncion|-25.3|-57.5
    America/Bahia|-13.0|-38.5
    America/Belem|-1.4|-48.5
    America/Belize|17.5|-88.2
    America/Blanc-Sablon|51.2|-58.6
    America/Boa_Vista|2.8|-60.7
    America/Bogota|4.6|-74.1
    America/Boise|43.6|-116.2
    America/Campo_Grande|-20.4|-54.6
    America/Cancun|21.2|-86.8
    America/Caracas|10.5|-66.9
    America/Cayenne|4.9|-52.3
    America/Chicago|41.8|-87.8
    America/Chihuahua|31.7|-106.5
    America/Costa_Rica|10.0|-84.2
    America/Cuiaba|-15.6|-56.1
    America/Curacao|12.2|-69.0
    America/Dawson_Creek|56.2|-120.8
    America/Denver|40.8|-111.9
    America/Detroit|42.3|-83.1
    America/Dominica|15.3|-61.4
    America/Edmonton|51.1|-114.1
    America/El_Salvador|14.0|-89.6
    America/Fortaleza|-3.7|-38.6
    America/Godthab|64.2|-51.7
    America/Goose_Bay|52.9|-66.9
    America/Grand_Turk|21.5|-71.1
    America/Grenada|12.1|-61.7
    America/Guadeloupe|16.2|-61.5
    America/Guatemala|14.6|-90.5
    America/Guayaquil|-2.2|-79.9
    America/Guyana|6.8|-58.2
    America/Halifax|44.7|-63.6
    America/Havana|23.1|-82.4
    America/Hermosillo|29.1|-111.0
    America/Indiana/Indianapolis|39.8|-86.2
    America/Inuvik|68.3|-133.7
    America/Iqaluit|63.8|-68.5
    America/Jamaica|18.0|-76.8
    America/Juneau|61.2|-149.9
    America/Kentucky/Louisville|38.2|-85.8
    America/Kentucky/Monticello|32.4|-80.7
    America/La_Paz|-17.8|-63.2
    America/Lima|-12.0|-77.1
    America/Los_Angeles|34.0|-118.2
    America/Maceio|-9.6|-35.7
    America/Managua|12.2|-86.3
    America/Manaus|-3.1|-60.0
    America/Martinique|14.6|-61.1
    America/Mazatlan|24.8|-107.4
    America/Menominee|45.8|-88.1
    America/Merida|21.0|-89.6
    America/Mexico_City|19.4|-99.1
    America/Moncton|46.1|-64.8
    America/Monterrey|25.7|-100.3
    America/Montevideo|-30.9|-55.6
    America/Montreal|45.5|-73.6
    America/Nassau|25.1|-77.4
    America/New_York|40.8|-74.0
    America/Nipigon|48.5|-81.3
    America/Nome|53.9|-166.5
    America/Nuuk|64.2|-51.7
    America/Panama|9.0|-79.5
    America/Pangnirtung|66.1|-65.8
    America/Paramaribo|5.8|-55.2
    America/Phoenix|33.5|-112.1
    America/Port-au-Prince|18.5|-72.3
    America/Port_of_Spain|10.7|-61.5
    America/Porto_Velho|-8.8|-63.9
    America/Puerto_Rico|18.4|-66.1
    America/Recife|-8.1|-34.9
    America/Regina|50.5|-104.6
    America/Resolute|67.8|-115.1
    America/Rio_Branco|-10.0|-67.8
    America/Santarem|-2.4|-54.7
    America/Santiago|-36.8|-73.1
    America/Santo_Domingo|19.5|-70.7
    America/Sao_Paulo|-23.6|-46.6
    America/St_Johns|47.6|-52.7
    America/St_Kitts|17.3|-62.7
    America/Swift_Current|52.2|-106.7
    America/Tegucigalpa|14.1|-87.2
    America/Thule|77.5|-69.3
    America/Thunder_Bay|48.4|-89.3
    America/Tijuana|32.5|-117.1
    America/Toronto|43.7|-79.4
    America/Vancouver|49.3|-123.1
    America/Whitehorse|60.7|-135.0
    America/Winnipeg|49.9|-97.2
    America/Yellowknife|62.4|-114.4
    Arctic/Longyearbyen|78.2|15.5
    Asia/Aden|12.8|45.0
    Asia/Almaty|43.3|76.9
    Asia/Amman|32.0|35.9
    Asia/Anadyr|64.7|177.5
    Asia/Aqtau|47.1|51.9
    Asia/Aqtobe|44.8|65.5
    Asia/Ashgabat|37.9|58.4
    Asia/Baghdad|33.3|44.4
    Asia/Bahrain|26.2|50.6
    Asia/Baku|40.4|49.9
    Asia/Bangkok|13.8|100.5
    Asia/Beirut|33.9|35.5
    Asia/Bishkek|42.9|74.6
    Asia/Brunei|4.9|114.9
    Asia/Calcutta|19.0|72.9
    Asia/Chongqing|23.1|113.3
    Asia/Colombo|9.7|80.0
    Asia/Damascus|36.2|37.2
    Asia/Dhaka|23.7|90.4
    Asia/Dili|-8.6|125.6
    Asia/Dubai|25.2|55.3
    Asia/Dushanbe|38.6|68.8
    Asia/Gaza|31.5|34.4
    Asia/Harbin|39.9|116.4
    Asia/Ho_Chi_Minh|10.8|106.7
    Asia/Hong_Kong|22.3|114.2
    Asia/Irkutsk|52.3|104.2
    Asia/Jakarta|-6.2|106.8
    Asia/Jayapura|-3.7|128.2
    Asia/Jerusalem|32.1|34.8
    Asia/Kabul|34.5|69.2
    Asia/Kamchatka|53.1|158.6
    Asia/Karachi|24.9|67.0
    Asia/Kashgar|38.4|77.3
    Asia/Kathmandu|27.7|85.3
    Asia/Katmandu|27.7|85.3
    Asia/Kolkata|19.0|72.9
    Asia/Krasnoyarsk|56.0|92.9
    Asia/Kuala_Lumpur|5.4|100.3
    Asia/Kuching|1.5|110.3
    Asia/Kuwait|29.4|48.0
    Asia/Magadan|59.6|150.8
    Asia/Makassar|-5.1|119.4
    Asia/Manila|14.6|121.0
    Asia/Muscat|23.6|58.6
    Asia/Nicosia|35.2|33.4
    Asia/Novosibirsk|55.0|83.0
    Asia/Omsk|55.0|73.4
    Asia/Oral|51.3|51.3
    Asia/Phnom_Penh|11.6|104.9
    Asia/Pontianak|-0.0|109.3
    Asia/Pyongyang|39.0|125.8
    Asia/Qatar|25.3|51.5
    Asia/Qyzylorda|42.3|69.6
    Asia/Rangoon|16.8|96.2
    Asia/Riyadh|24.6|46.8
    Asia/Saigon|10.8|106.7
    Asia/Sakhalin|47.0|142.7
    Asia/Samarkand|39.7|66.9
    Asia/Seoul|37.6|127.0
    Asia/Shanghai|31.2|121.4
    Asia/Singapore|1.3|103.9
    Asia/Taipei|25.0|121.6
    Asia/Tashkent|41.3|69.3
    Asia/Tbilisi|41.7|44.8
    Asia/Tehran|35.7|51.4
    Asia/Thimphu|27.5|89.6
    Asia/Tokyo|35.7|139.7
    Asia/Ulaanbaatar|47.9|106.9
    Asia/Urumqi|43.8|87.6
    Asia/Vientiane|18.0|102.6
    Asia/Vladivostok|43.1|131.9
    Asia/Yakutsk|52.1|113.5
    Asia/Yangon|16.8|96.2
    Asia/Yekaterinburg|56.9|60.6
    Asia/Yerevan|40.2|44.5
    Atlantic/Azores|37.7|-25.7
    Atlantic/Bermuda|32.3|-64.8
    Atlantic/Canary|28.1|-15.4
    Atlantic/Cape_Verde|14.9|-23.5
    Atlantic/Faroe|62.2|-6.5
    Atlantic/Madeira|32.6|-16.9
    Atlantic/Reykjavik|64.2|-22.0
    Atlantic/South_Georgia|-54.3|-36.5
    Atlantic/Stanley|-51.7|-57.8
    Australia/Adelaide|-34.9|138.6
    Australia/Brisbane|-27.5|153.0
    Australia/Broken_Hill|-31.9|141.4
    Australia/Darwin|-12.4|130.9
    Australia/Hobart|-42.9|147.3
    Australia/Lindeman|-16.5|145.5
    Australia/Melbourne|-38.1|145.3
    Australia/Perth|-32.0|115.8
    Europe/Amsterdam|52.1|4.3
    Europe/Belgrade|44.8|20.5
    Europe/Berlin|52.5|13.4
    Europe/Bratislava|48.2|17.1
    Europe/Brussels|50.8|4.3
    Europe/Bucharest|44.4|26.1
    Europe/Budapest|47.5|19.1
    Europe/Chisinau|47.0|28.9
    Europe/Copenhagen|55.7|12.6
    Europe/Dublin|53.3|-6.3
    Europe/Gibraltar|36.1|-5.4
    Europe/Helsinki|60.2|24.9
    Europe/Istanbul|41.1|29.0
    Europe/Kaliningrad|54.7|20.5
    Europe/Kiev|50.4|30.5
    Europe/Kyiv|50.4|30.5
    Europe/Lisbon|38.7|-9.1
    Europe/Ljubljana|46.1|14.5
    Europe/London|51.5|-0.1
    Europe/Luxembourg|49.6|6.1
    Europe/Madrid|40.4|-3.7
    Europe/Malta|35.9|14.5
    Europe/Minsk|53.9|27.6
    Europe/Monaco|43.7|7.4
    Europe/Moscow|59.9|30.3
    Europe/Oslo|59.9|10.7
    Europe/Paris|48.9|2.3
    Europe/Podgorica|42.5|19.3
    Europe/Prague|49.8|18.2
    Europe/Riga|57.0|24.1
    Europe/Rome|41.9|12.5
    Europe/Samara|53.2|50.1
    Europe/San_Marino|43.9|12.4
    Europe/Sarajevo|43.9|18.4
    Europe/Simferopol|46.5|30.7
    Europe/Skopje|42.0|21.4
    Europe/Sofia|42.7|23.3
    Europe/Stockholm|59.4|18.1
    Europe/Tallinn|59.4|24.7
    Europe/Tirane|41.3|19.8
    Europe/Uzhgorod|49.8|24.0
    Europe/Vaduz|47.1|9.5
    Europe/Vatican|41.9|12.5
    Europe/Vienna|48.2|16.4
    Europe/Vilnius|54.7|25.3
    Europe/Volgograd|48.7|44.5
    Europe/Warsaw|50.3|19.0
    Europe/Zagreb|45.8|16.0
    Europe/Zaporozhye|50.0|36.2
    Europe/Zurich|46.2|6.1
    Indian/Antananarivo|-18.9|47.5
    Indian/Comoro|-11.7|43.2
    Indian/Mahe|-4.6|55.4
    Indian/Mauritius|-20.2|57.5
    Indian/Mayotte|-12.8|45.3
    Indian/Reunion|-20.9|55.4
    Pacific/Auckland|-36.8|174.8
    Pacific/Efate|-17.7|168.3
    Pacific/Enderbury|-8.5|-172.5
    Pacific/Fiji|-18.1|178.4
    Pacific/Funafuti|-8.5|179.2
    Pacific/Galapagos|-0.9|-89.6
    Pacific/Guadalcanal|-9.4|159.9
    Pacific/Guam|13.5|144.8
    Pacific/Honolulu|21.3|-157.9
    Pacific/Majuro|7.1|171.4
    Pacific/Noumea|-22.3|166.4
    Pacific/Pago_Pago|-14.3|-170.7
    Pacific/Palau|7.3|134.5
    Pacific/Ponape|6.9|158.1
    Pacific/Port_Moresby|-9.5|147.2
    Pacific/Saipan|15.2|145.8
    Pacific/Tahiti|-17.5|-149.6
    Pacific/Tarawa|1.3|173.0
    Pacific/Tongatapu|-21.1|-175.2
    """
