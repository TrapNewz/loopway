#!/usr/bin/env python3
"""Writes Core/Sources/LoopwayCore/PlaceTable.swift: the cities and countries VPN servers are in.

tools/places.py <ne_10m_populated_places.geojson> <airports.csv>

The lists below are ours: codes, names in both languages, and other ways to write them. The
coordinates are public facts, rounded to 0.1 degrees:
- Natural Earth, public domain, https://github.com/nvkelso/natural-earth-vector (geojson/)
- where a city isn't in there, its airport: OurAirports, public domain,
  https://github.com/davidmegginson/ourairports-data

Codes are saved in choices and favourites, so none may ever change. `x` begins the codes of
states, and `xxx` means that only the country is known: no city may be called that.
"""
import csv
import json
import sys
import unicodedata
from pathlib import Path

# code | English | French | state | latitude, longitude if they are from the first version | other names
# A `?` in front of a name: it is also a word or somebody's name, and counts only together with
# its country. Three letters among the other names are codes of airports and the like.
CITIES = """
ad-alv|Andorra la Vella|Andorre-la-Vieille||42.5,1.5|leu
ae-dxb|Dubai|Dubaï||dub
ae-auh|Abu Dhabi|Abou Dabi||
af-kbl|Kabul|Kaboul||
al-tia|Tirana|Tirana||41.3,19.8|
am-evn|Yerevan|Erevan||
ao-lad|Luanda|Luanda||
ar-bue|Buenos Aires|Buenos Aires||-34.5,-58.7|bua,eze
ar-cor|Cordoba|Córdoba||
at-vie|?Vienna|Vienne||48.2,16.4|wien
at-grz|Graz|Graz||
at-klu|Klagenfurt|Klagenfurt||
at-lnz|Linz|Linz||
at-szg|Salzburg|Salzbourg||
au-adl|?Adelaide|?Adélaïde||-34.9,138.6|
au-bne|Brisbane|Brisbane||-27.5,153.0|
au-cbr|Canberra|Canberra||
au-hba|Hobart|Hobart||
au-mel|Melbourne|Melbourne||-37.8,144.9|
au-per|Perth|Perth||-32.0,115.9|
au-syd|?Sydney|?Sydney||-33.9,151.2|
az-bak|Baku|Bakou||gyd
ba-sjj|Sarajevo|Sarajevo||
ba-nvt|Novi Travnik|Novi Travnik||44.2,17.7|
bd-dac|Dhaka|Dacca||
be-anr|Antwerp|Anvers||antwerpen
be-bru|Brussels|Bruxelles||50.8,4.3|brussel
be-ost|Ostend|Ostende||
bg-sof|?Sofia|?Sofia||42.7,23.3|
bh-bah|Manama|Manama||
bn-bwn|Bandar Seri Begawan|Bandar Seri Begawan||
bo-lpb|La Paz|La Paz||
bo-sre|Sucre|?Sucre||
bo-vvi|Santa Cruz|Santa Cruz||srz
br-for|Fortaleza|Fortaleza||-3.7,-38.5|
br-rio|Rio de Janeiro|Rio de Janeiro||rio,gig
br-sao|Sao Paulo|São Paulo||-23.5,-46.6|gru
bs-nas|Nassau|Nassau||
bt-pbh|Thimphu|Thimphou||
bw-gbe|Gaborone|Gaborone||
by-msq|Minsk|Minsk||
bz-bze|Belize City|Belize City||
bz-blp|Belmopan|Belmopan||bcv
ca-yeg|Edmonton|Edmonton||
ca-yhz|Halifax|Halifax||
ca-mtr|Montreal|Montréal||45.5,-73.6|yul,mon,mtl,beauharnois
ca-yow|Ottawa|Ottawa||
ca-yqb|Quebec City|Ville de Québec||
ca-yqr|?Regina|?Regina||
ca-yxe|Saskatoon|Saskatoon||
ca-tor|Toronto|Toronto||43.7,-79.4|yyz
ca-van|Vancouver|Vancouver||49.2,-123.1|yvr
ca-yyc|Calgary|Calgary||51.0,-114.1|cgy
ca-yyj|?Victoria|?Victoria||
ca-ywg|Winnipeg|Winnipeg||
cd-fih|Kinshasa|Kinshasa||
ch-bsl|Basel|Bâle||
ch-brn|Bern|Berne||
ch-gva|Geneva|Genève||geneve,genf,gen
ch-lug|Lugano|Lugano||
ch-zrh|Zurich|Zurich||47.4,8.6|zur
ci-abj|Abidjan|Abidjan||
cl-scl|?Santiago|?Santiago||-33.4,-70.7|san
cl-kna|Vina del Mar|Viña del Mar||
cn-pek|Beijing|Pékin||bjs
cn-ctu|Chengdu|Chengdu||
cn-can|Guangzhou|Canton||
cn-sha|Shanghai|Shanghai||pvg
cn-szx|Shenzhen|Shenzhen||
co-bog|Bogota|Bogota||4.6,-74.1|
co-mde|Medellin|Medellín||
cr-sjo|San Jose|San José||sjn
cu-hav|Havana|La Havane||
cy-lca|Larnaca|Larnaca||
cy-lim|Limassol|Limassol||34.7,33.0|
cy-nic|Nicosia|Nicosie||35.2,33.4|
cz-brq|Brno|Brno||
cz-prg|Prague|Prague||50.1,14.5|praha,pra
de-ber|Berlin|Berlin||52.5,13.4|
de-bre|Bremen|Brême||
de-cgn|?Cologne|?Cologne||koln
de-dus|Dusseldorf|Dusseldorf||51.2,6.8|duesseldorf
de-erf|Erfurt|Erfurt||
de-fks|Falkenstein|Falkenstein||50.5,12.4|
de-fra|Frankfurt|Francfort||50.1,8.7|frankfurt am main,ffm
de-ham|Hamburg|Hambourg||
de-haj|Hanover|Hanovre||hannover
de-lej|Leipzig|Leipzig||
de-lim|Limburg|Limbourg||50.4,8.1|
de-muc|Munich|Munich||munchen,muenchen,mun
de-nue|Nuremberg|Nuremberg||nurnberg,nuernberg,nbg
de-str|Stuttgart|Stuttgart||
dk-aar|Aarhus|Aarhus||
dk-cph|Copenhagen|Copenhague||55.7,12.6|kobenhavn
do-sdq|Santo Domingo|Saint-Domingue||
dz-alg|Algiers|Alger||
ec-gye|Guayaquil|Guayaquil||
ec-uio|Quito|Quito||
ee-tll|Tallinn|Tallinn||59.4,24.8|
eg-cai|Cairo|Le Caire||
es-alc|Alicante|Alicante||
es-bcn|Barcelona|Barcelone||41.4,2.2|
es-bio|Bilbao|Bilbao||
es-mad|Madrid|Madrid||40.4,-3.7|
es-agp|Malaga|Malaga||
es-svq|Seville|Séville||sevilla
es-vlc|?Valencia|?Valence||39.5,-0.4|
et-add|Addis Ababa|Addis-Abeba||
fi-hel|Helsinki|Helsinki||60.2,24.9|
fi-oul|Oulu|Oulu||
fj-suv|Suva|Suva||
fj-nan|Nadi|Nadi||
fr-bod|Bordeaux|Bordeaux||44.8,-0.6|
fr-cqf|Calais|Calais||
fr-gra|Gravelines|Gravelines||51.0,2.1|
fr-lil|Lille|Lille||
fr-lys|Lyon|Lyon||lyo
fr-mrs|Marseille|Marseille||43.3,5.4|marseilles
fr-mpl|Montpellier|Montpellier||
fr-nte|Nantes|Nantes||
fr-nce|?Nice|?Nice||
fr-par|Paris|Paris||48.9,2.3|cdg
fr-rnx|Roubaix|Roubaix||50.7,3.2|rbx
fr-sxb|Strasbourg|Strasbourg||sbg
fr-tls|Toulouse|Toulouse||
gb-bfs|Belfast|Belfast||
gb-bhx|Birmingham|Birmingham||
gb-brs|Bristol|Bristol||
gb-cwl|Cardiff|Cardiff||
gb-cov|Coventry|Coventry||cvt
gb-edi|Edinburgh|Édimbourg||
gb-eri|Erith|Erith||51.5,0.2|
gb-glw|Glasgow|Glasgow||55.9,-4.3|gla
gb-lba|Leeds|Leeds||
gb-lpl|Liverpool|Liverpool||
gb-lon|London|Londres||51.5,-0.1|lhr,ldn,docklands
gb-mai|Maidenhead|Maidenhead||51.5,-0.7|
gb-mnc|Manchester|Manchester||53.5,-2.2|man
gb-ncl|Newcastle|Newcastle||
gb-sou|Southampton|Southampton||
ge-tbs|Tbilisi|Tbilissi||
gh-acc|Accra|Accra||
gi-gib|Gibraltar|Gibraltar||
gl-goh|Nuuk|Nuuk||
gr-ath|Athens|Athènes||38.0,23.7|athina
gr-skg|Thessaloniki|Thessalonique||
gt-gua|Guatemala City|Guatemala||
gu-gum|Hagatna|Hagåtña||
hk-hkg|Hong Kong|Hong Kong||22.3,114.2|
hn-tgu|Tegucigalpa|Tegucigalpa||
hr-zag|Zagreb|Zagreb||45.8,16.0|
ht-pap|Port-au-Prince|Port-au-Prince||
hu-bud|Budapest|Budapest||47.5,19.1|
id-jpu|Jakarta|Jakarta||-6.2,106.9|jak,cgk
id-dps|Denpasar|Denpasar||
ie-ork|?Cork|?Cork||
ie-dub|Dublin|Dublin||53.4,-6.3|
il-hfa|Haifa|Haïfa||
il-hln|Holon|Holon||32.0,34.8|
il-jrs|Jerusalem|Jérusalem||
il-ptk|Petah Tikva|Petah Tikva||32.1,34.9|
il-tlv|Tel Aviv|Tel-Aviv||32.1,34.8|tel aviv yafo
im-iom|?Douglas|?Douglas||
in-blr|Bangalore|Bangalore||bengaluru
in-maa|Chennai|Chennai||
in-del|Delhi|Delhi||new delhi
in-hyd|Hyderabad|Hyderabad||
in-ccu|Kolkata|Calcutta||
in-bom|Mumbai|Mumbai||mum
in-pnq|Pune|Pune||
iq-bgw|Baghdad|Bagdad||
ir-thr|Tehran|Téhéran||
is-rkv|Reykjavik|Reykjavik||kef,rey
it-bgy|Bergamo|Bergame||
it-blq|Bologna|Bologne||
it-qcs|Cosenza|Cosenza||39.3,16.3|
it-flr|?Florence|?Florence||firenze
it-goa|?Genoa|?Gênes||genova
it-mil|?Milan|?Milan||45.5,9.2|milano,mxp,assago
it-nap|Naples|Naples||napoli
it-pmo|Palermo|Palerme||38.1,13.4|
it-psa|?Pisa|?Pise||
it-rom|Rome|Rome||roma,fco
it-trn|Turin|Turin||torino
it-vce|Venice|Venise||venezia
je-jer|Saint Helier|Saint-Hélier||49.2,-2.1|
jm-kin|?Kingston|?Kingston||
jm-mbj|Montego Bay|Montego Bay||
jo-amm|Amman|Amman||
jp-fuk|Fukuoka|Fukuoka||
jp-kaw|Kawasaki|?Kawasaki||
jp-ngo|Nagoya|Nagoya||
jp-osa|Osaka|Osaka||34.7,135.5|kix
jp-spk|Sapporo|Sapporo||cts
jp-tyo|Tokyo|Tokyo||35.7,139.8|tok,nrt,hnd
ke-nbo|Nairobi|Nairobi||
kg-fru|Bishkek|Bichkek||
kh-pnh|Phnom Penh|Phnom Penh||
kr-pus|Busan|Busan||
kr-sel|Seoul|Séoul||seo,icn
kw-kwi|Kuwait City|Koweït||
ky-gcm|George Town|George Town||
kz-ala|Almaty|Almaty||
kz-ast|Astana|Astana||nqz,nur sultan
kz-ura|?Oral|?Oral||51.2,51.4|uralsk
la-vte|Vientiane|Vientiane||
lb-bey|Beirut|Beyrouth||
li-qvu|Vaduz|Vaduz||
lk-cmb|?Colombo|?Colombo||
lt-kun|Kaunas|Kaunas||
lt-sqq|Siauliai|Šiauliai||
lt-vno|Vilnius|Vilnius||
lu-lux|Luxembourg|Luxembourg||ste,luxemburg,steinsel
lv-rix|Riga|Riga||rig
ly-tip|Tripoli|Tripoli||
ma-cas|Casablanca|Casablanca||cmn
ma-rab|Rabat|?Rabat||rba
mc-mcm|Monaco|Monaco||43.7,7.4|monte carlo
md-kiv|Chisinau|Chișinău||chi
me-tgd|Podgorica|Podgorica||
mg-tnr|Antananarivo|Antananarivo||
mk-skp|Skopje|Skopje||
mm-nyt|Naypyidaw|Naypyidaw||
mm-rgn|Yangon|Rangoun||
mn-uln|Ulaanbaatar|Oulan-Bator||ulan bator
mo-mfm|Macao|Macao||macau,taipa
mt-mla|Valletta|La Valette||
mu-plu|Port Louis|Port-Louis||
mv-mle|?Male|?Malé||
mx-gdl|Guadalajara|Guadalajara||
mx-mex|Mexico City|Mexico||ciudad de mexico,mxc,cdmx
mx-mty|Monterrey|Monterrey||
mx-mzt|Mazatlan|Mazatlán||23.2,-106.4|
mx-qro|Queretaro|Querétaro||20.6,-100.4|santiago de queretaro
my-jhb|Johor Bahru|Johor Bahru||
my-kul|Kuala Lumpur|Kuala Lumpur||3.1,101.7|
mz-mpm|Maputo|Maputo||
na-wdh|Windhoek|Windhoek||
nc-nou|Noumea|Nouméa||
ng-abv|Abuja|Abuja||
ng-los|Lagos|Lagos||6.5,3.4|lag
ni-mga|Managua|Managua||
nl-alb|Alblasserdam|Alblasserdam||51.9,4.7|
nl-ams|Amsterdam|Amsterdam||52.4,4.9|
nl-ein|Eindhoven|Eindhoven||
nl-hag|The Hague|La Haye||den haag,thehague
nl-naa|Naaldwijk|Naaldwijk||52.0,4.2|
nl-rtm|Rotterdam|Rotterdam||
no-bgo|Bergen|Bergen||
no-lyr|Longyearbyen|Longyearbyen||78.2,15.6|
no-osl|Oslo|Oslo||59.9,10.8|
no-svg|Stavanger|Stavanger||59.0,5.7|
no-trd|Trondheim|Trondheim||
np-ktm|Kathmandu|Katmandou||
nz-akl|Auckland|Auckland||-36.8,174.8|
nz-chc|Christchurch|Christchurch||
nz-wlg|?Wellington|?Wellington||
om-mct|Muscat|Mascate||
om-sll|Salalah|Salalah||
pa-pty|Panama City|Panama||pac
pe-lim|Lima|Lima||-12.0,-77.0|
pg-pom|Port Moresby|Port Moresby||
ph-ceb|Cebu|Cebu||
ph-mnl|Manila|Manille||14.6,121.0|
pk-isb|Islamabad|Islamabad||
pk-khi|Karachi|Karachi||
pk-lhe|Lahore|Lahore||
pl-gdn|Gdansk|Gdańsk||
pl-krk|Krakow|Cracovie||cracow
pl-trn|Torun|Toruń||53.0,18.6|
pl-waw|Warsaw|Varsovie||52.2,21.0|warszawa,war
pl-wro|Wroclaw|Wrocław||
pr-sju|San Juan|San Juan||
pt-lei|Leiria|Leiria||39.7,-8.8|
pt-lis|Lisbon|Lisbonne||38.7,-9.1|lisboa
pt-opo|?Porto|?Porto||
py-asu|Asuncion|Asuncion||
qa-doh|Doha|Doha||
re-run|Saint-Denis|Saint-Denis||
ro-buh|Bucharest|Bucarest||44.4,26.1|buc,otp,bucuresti
rs-beg|Belgrade|Belgrade||44.8,20.5|beograd
ru-mow|Moscow|Moscou||moskva,mos
ru-ovb|Novosibirsk|Novossibirsk||
ru-kja|Krasnoyarsk|Krasnoïarsk||
ru-led|Saint Petersburg|Saint-Pétersbourg||st petersburg,stpetersburg
rw-kgl|Kigali|Kigali||
sa-jed|Jeddah|Djeddah||
sa-ruh|Riyadh|Riyad||
sd-krt|Khartoum|Khartoum||
se-got|Gothenburg|Göteborg||57.7,12.0|gbg
se-had|Halmstad|Halmstad||
se-mma|Malmö|Malmö||55.6,13.0|malmoe,mmx
se-sto|Stockholm|Stockholm||59.3,18.1|arn,kista,nacka
se-sdl|Sundsvall|Sundsvall||
se-upp|Uppsala|Uppsala||
sg-sin|Singapore|Singapour||1.3,103.9|sng,jurong
si-lju|Ljubljana|Ljubljana||46.1,14.5|
sk-bts|Bratislava|Bratislava||48.1,17.1|
sm-sai|San Marino|Saint-Marin||43.9,12.5|
sn-dkr|Dakar|Dakar||
sr-pbm|Paramaribo|Paramaribo||
sv-sal|San Salvador|San Salvador||
sy-dam|Damascus|Damas||
th-bkk|Bangkok|Bangkok||13.8,100.5|
tj-dyu|Dushanbe|Douchanbé||
tm-asb|Ashgabat|Achgabat||
tn-tun|Tunis|Tunis||
tr-ank|Ankara|Ankara||esb
tr-ayt|Antalya|Antalya||
tr-bur|Bursa|Bursa||40.2,29.1|
tr-ist|Istanbul|Istanbul||41.0,29.0|
tr-izm|Izmir|Izmir||adb
tt-pos|Port of Spain|Port-d’Espagne||
tw-txg|Taichung|Taichung||taichung city
tw-tpe|Taipei|Taipei||tai
tz-dar|Dar es Salaam|Dar es Salaam||
ua-hrk|Kharkiv|Kharkiv||
ua-iev|Kyiv|Kyiv||50.5,30.5|kiev,kyyiv,kbp
ua-lwo|Lviv|Lviv||
ua-nlv|Mykolaiv|Mykolaïv||nikolaev
ua-ods|Odesa|Odessa||odessa
ug-ebb|Kampala|Kampala||kla
us-abq|Albuquerque|Albuquerque|NM|
us-anc|Anchorage|Anchorage|AK|
us-avl|Asheville|Asheville|NC|
us-qas|Ashburn|Ashburn|VA|39.0,-77.5|ash,iad
us-atl|Atlanta|Atlanta|GA|33.8,-84.4|
us-aus|?Austin|?Austin|TX|
us-bwi|Baltimore|Baltimore|MD|
us-bdn|?Bend|?Bend|OR|
us-bil|Billings|Billings|MT|
us-bhm|Birmingham|Birmingham|AL|
us-boi|Boise|Boise|ID|
us-bos|Boston|Boston|MA|42.4,-71.1|
us-buf|?Buffalo|?Buffalo|NY|
us-btv|Burlington|Burlington|VT|
us-clt|?Charlotte|?Charlotte|NC|
us-cys|Cheyenne|Cheyenne|WY|
us-chi|Chicago|Chicago|IL|41.9,-87.6|ord
us-cvg|Cincinnati|Cincinnati|OH|
us-cle|Cleveland|Cleveland|OH|
us-cae|?Columbia|?Columbia|SC|
us-cmh|?Columbus|?Columbus|OH|
us-dal|?Dallas|?Dallas|TX|32.9,-97.0|dfw
us-den|?Denver|?Denver|CO|39.7,-105.0|
us-dsm|Des Moines|Des Moines|IA|
us-det|Detroit|Detroit|MI|42.3,-83.0|dtw
us-dbq|Dubuque|Dubuque|IA|
us-far|Fargo|Fargo|ND|
us-fmt|Fremont|Fremont|CA|37.5,-122.0|
us-gfk|Grand Forks|Grand Forks|ND|
us-hnl|Honolulu|Honolulu|HI|
us-hou|?Houston|?Houston|TX|29.7,-95.4|iah
us-ida|Idaho Falls|Idaho Falls|ID|
us-ind|Indianapolis|Indianapolis|IN|
us-jan|?Jackson|?Jackson|MS|
us-jax|Jacksonville|Jacksonville|FL|
us-mkc|Kansas City|Kansas City|MO|39.1,-94.6|kan,mci
us-las|Las Vegas|Las Vegas|NV|
us-lan|Lansing|Lansing|MI|
us-lit|Little Rock|Little Rock|AR|
us-lax|Los Angeles|Los Angeles|CA|34.1,-118.2|
us-sdf|Louisville|Louisville|KY|
us-ltm|Latham|Latham|NY|42.7,-73.8|
us-msn|?Madison|?Madison|WI|
us-mht|Manchester|Manchester|NH|
us-mem|Memphis|Memphis|TN|
us-mia|Miami|Miami|FL|25.8,-80.2|
us-mke|Milwaukee|Milwaukee|WI|
us-msp|Minneapolis|Minneapolis|MN|
us-mgm|Montgomery|Montgomery|AL|
us-bna|Nashville|Nashville|TN|
us-msy|New Orleans|La Nouvelle-Orléans|LA|
us-nyc|New York|New York|NY|40.7,-73.9|jfk,new york city,nouvelle york,manhattan
us-ewr|Newark|Newark|NJ|
us-orf|Norfolk|Norfolk|VA|
us-okc|Oklahoma City|Oklahoma City|OK|35.5,-97.6|
us-oma|Omaha|Omaha|NE|
us-orl|?Orlando|?Orlando|FL|mco
us-phl|Philadelphia|Philadelphie|PA|
us-phx|?Phoenix|?Phoenix|AZ|33.4,-112.1|
us-pit|Pittsburgh|Pittsburgh|PA|
us-pdx|Portland|Portland|OR|45.5,-122.9|
us-pwm|Portland|Portland|ME|
us-pvd|?Providence|?Providence|RI|
us-rag|Raleigh|Raleigh|NC|35.8,-78.6|rdu
us-ric|Richmond|Richmond|VA|
us-roc|Rochester|Rochester|NY|
us-smf|Sacramento|Sacramento|CA|
us-stl|Saint Louis|Saint-Louis|MO|st louis,stlouis
us-slc|Salt Lake City|Salt Lake City|UT|40.8,-111.9|
us-sat|San Antonio|San Antonio|TX|
us-san|San Diego|San Diego|CA|
us-sfo|San Francisco|San Francisco|CA|37.7,-122.4|
us-sjc|San Jose|San Jose|CA|37.3,-121.9|silicon valley
us-snc|Santa Clara|Santa Clara|CA|37.4,-122.0|
us-sea|Seattle|Seattle|WA|47.6,-122.3|
us-uyk|Secaucus|Secaucus|NJ|40.8,-74.1|
us-fsd|Sioux Falls|Sioux Falls|SD|
us-sbn|South Bend|South Bend|IN|
us-tpa|Tampa|Tampa|FL|
us-tus|Tucson|Tucson|AZ|
us-txc|McAllen|McAllen|TX|26.2,-98.2|
us-was|Washington DC|Washington||38.9,-77.0|washington,washingtondc,dca
us-ict|Wichita|Wichita|KS|
us-ilg|Wilmington|Wilmington|DE|
uy-mvd|Montevideo|Montevideo||
uz-skd|Samarkand|Samarcande||
uz-tas|Tashkent|Tachkent||
ve-ccs|Caracas|Caracas||car
vn-han|Hanoi|Hanoï||
vn-sgn|Ho Chi Minh City|Hô Chi Minh-Ville||hcm,ho chi minh,saigon
ye-sah|Sanaa|Sanaa||
za-cpt|Cape Town|Le Cap||
za-dur|Durban|Durban||
za-jnb|Johannesburg|Johannesburg||-26.2,28.0|
zm-lun|Lusaka|Lusaka||
zw-hre|Harare|Harare||
"""

# country, state | code | English | French | the city in the table that stands for it
# Where only the state is known, it is most likely in or near that city.
STATES = """
us AL xal|Alabama|Alabama|us-bhm
us AK xak|Alaska|Alaska|us-anc
us AZ xaz|Arizona|Arizona|us-phx
us AR xar|Arkansas|Arkansas|us-lit
us CA xca|California|Californie|us-lax
us CO xco|Colorado|Colorado|us-den
us CT xct|Connecticut|Connecticut|41.8,-72.7
us DE xde|Delaware|Delaware|us-ilg
us FL xfl|Florida|Floride|us-mia
us GA xga|?Georgia|?Géorgie|us-atl
us HI xhi|Hawaii|Hawaï|us-hnl
us ID xid|Idaho|Idaho|us-boi
us IL xil|Illinois|Illinois|us-chi
us IN xin|Indiana|Indiana|us-ind
us IA xia|Iowa|Iowa|us-dsm
us KS xks|Kansas|Kansas|us-ict
us KY xky|Kentucky|Kentucky|us-sdf
us - xla|Louisiana|Louisiane|us-msy
us ME xme|Maine|Maine|us-pwm
us MD xmd|Maryland|Maryland|us-bwi
us MA xma|Massachusetts|Massachusetts|us-bos
us MI xmi|Michigan|Michigan|us-det
us MN xmn|Minnesota|Minnesota|us-msp
us MS xms|Mississippi|Mississippi|us-jan
us MO xmo|Missouri|Missouri|us-mkc
us MT xmt|?Montana|?Montana|us-bil
us NE xne|Nebraska|Nebraska|us-oma
us NV xnv|Nevada|Nevada|us-las
us NH xnh|New Hampshire|New Hampshire|us-mht
us NJ xnj|New Jersey|New Jersey|us-uyk
us NM xnm|New Mexico|Nouveau-Mexique|us-abq
us NC xnc|North Carolina|Caroline du Nord|us-rag
us ND xnd|North Dakota|Dakota du Nord|us-far
us OH xoh|Ohio|Ohio|us-cmh
us OK xok|Oklahoma|Oklahoma|us-okc
us OR xor|Oregon|Oregon|us-pdx
us PA xpa|Pennsylvania|Pennsylvanie|us-phl
us RI xri|Rhode Island|Rhode Island|us-pvd
us SC xsc|South Carolina|Caroline du Sud|us-cae
us SD xsd|South Dakota|Dakota du Sud|us-fsd
us TN xtn|Tennessee|Tennessee|us-bna
us TX xtx|Texas|Texas|us-dal
us UT xut|Utah|Utah|us-slc
us VT xvt|Vermont|Vermont|us-btv
us VA xva|?Virginia|?Virginie|us-qas
us WA xwa|?Washington|?Washington|us-sea
us WV xwv|West Virginia|Virginie-Occidentale|38.4,-81.6
us WI xwi|Wisconsin|Wisconsin|us-mke
us WY xwy|Wyoming|Wyoming|us-cys
ca AB xab|?Alberta|?Alberta|ca-yyc
ca BC xbc|British Columbia|Colombie-Britannique|ca-van
ca MB xmb|Manitoba|Manitoba|ca-ywg
ca NB xnb|New Brunswick|Nouveau-Brunswick|46.1,-64.8
ca NL xnl|Newfoundland|Terre-Neuve|47.6,-52.7
ca NS xns|Nova Scotia|Nouvelle-Écosse|ca-yhz
ca ON xon|Ontario|Ontario|ca-tor
ca QC xqc|Quebec|Québec|ca-mtr
ca SK xsk|Saskatchewan|Saskatchewan|ca-yqr
au NSW xns|New South Wales|Nouvelle-Galles du Sud|au-syd
au QLD xqd|Queensland|Queensland|au-bne
au SA xsa|South Australia|Australie-Méridionale|au-adl
au VIC xvc|?Victoria|?Victoria|au-mel
au WA xwa|Western Australia|Australie-Occidentale|au-per
"""

# code | English | French | the city that stands for it, or where it is | other names
COUNTRIES = """
ad|Andorra|Andorre|ad-alv|
ae|United Arab Emirates|Émirats arabes unis|ae-dxb|uae,emirates,emirats
af|Afghanistan|Afghanistan|af-kbl|
ag|Antigua and Barbuda|Antigua-et-Barbuda|17.1,-61.8|antigua
ai|Anguilla|Anguilla|18.2,-63.1|
al|Albania|Albanie|al-tia|
am|Armenia|Arménie|am-evn|
ao|Angola|Angola|ao-lad|
aq|Antarctica|Antarctique|-77.8,166.7|
ar|Argentina|Argentine|ar-bue|
as|American Samoa|Samoa américaines|-14.3,-170.7|
at|Austria|Autriche|at-vie|osterreich
au|Australia|Australie|au-syd|
aw|Aruba|Aruba|12.5,-70.0|
ax|Åland Islands|Îles Åland|60.1,19.9|aland
az|Azerbaijan|Azerbaïdjan|az-bak|
ba|Bosnia and Herzegovina|Bosnie-Herzégovine|ba-sjj|bosnia,bosnie,bosnia herzegovina
bb|Barbados|Barbade|13.1,-59.6|
bd|Bangladesh|Bangladesh|bd-dac|
be|Belgium|Belgique|be-bru|
bf|Burkina Faso|Burkina Faso|12.4,-1.5|
bg|Bulgaria|Bulgarie|bg-sof|
bh|Bahrain|Bahreïn|bh-bah|
bi|Burundi|Burundi|-3.4,29.4|
bj|Benin|Bénin|6.4,2.5|
bl|Saint Barthelemy|Saint-Barthélemy|17.9,-62.8|
bm|Bermuda|Bermudes|32.3,-64.8|
bn|Brunei|Brunei|bn-bwn|brunei darussalam
bo|Bolivia|Bolivie|bo-lpb|
bq|Caribbean Netherlands|Pays-Bas caribéens|12.2,-68.3|bonaire
br|Brazil|Brésil|br-sao|brasil
bs|Bahamas|Bahamas|bs-nas|the bahamas
bt|Bhutan|Bhoutan|bt-pbh|
bv|Bouvet Island|Île Bouvet|-54.4,3.4|
bw|Botswana|Botswana|bw-gbe|
by|Belarus|Biélorussie|by-msq|
bz|Belize|Belize|bz-bze|
ca|Canada|Canada|ca-tor|
cc|Cocos Islands|Îles Cocos|-12.2,96.8|cocos
cd|DR Congo|RD Congo|cd-fih|democratic republic of the congo,republique democratique du congo
cf|Central African Republic|République centrafricaine|4.4,18.6|
cg|Republic of the Congo|République du Congo|-4.3,15.3|
ch|Switzerland|Suisse|ch-zrh|schweiz
ci|Ivory Coast|Côte d’Ivoire|ci-abj|
ck|Cook Islands|Îles Cook|-21.2,-159.8|
cl|Chile|Chili|cl-scl|
cm|Cameroon|Cameroun|3.9,11.5|
cn|China|Chine|cn-sha|
co|Colombia|Colombie|co-bog|
cr|Costa Rica|Costa Rica|cr-sjo|
cu|Cuba|Cuba|cu-hav|
cv|Cape Verde|Cap-Vert|14.9,-23.5|cabo verde
cw|Curaçao|Curaçao|12.1,-68.9|
cx|Christmas Island|Île Christmas|-10.4,105.7|
cy|Cyprus|Chypre|cy-nic|
cz|Czechia|Tchéquie|cz-prg|czech republic,republique tcheque,czech
de|Germany|Allemagne|de-fra|deutschland
dj|Djibouti|Djibouti|11.6,43.1|
dk|Denmark|Danemark|dk-cph|
dm|Dominica|?Dominique|15.3,-61.4|
do|Dominican Republic|République dominicaine|do-sdq|
dz|Algeria|Algérie|dz-alg|
ec|Ecuador|Équateur|ec-gye|
ee|Estonia|Estonie|ee-tll|
eg|Egypt|Égypte|eg-cai|
eh|Western Sahara|Sahara occidental|27.1,-13.2|
er|Eritrea|Érythrée|15.3,38.9|
es|Spain|Espagne|es-mad|espana
et|Ethiopia|Éthiopie|et-add|
fi|Finland|Finlande|fi-hel|
fj|Fiji|Fidji|fj-suv|
fk|Falkland Islands|Îles Malouines|-51.7,-57.9|falklands
fm|Micronesia|Micronésie|6.9,158.2|
fo|Faroe Islands|Îles Féroé|62.0,-6.8|
fr|France|France|fr-par|
ga|Gabon|Gabon|0.4,9.5|
gb|United Kingdom|Royaume-Uni|gb-lon|great britain,grande bretagne,england,angleterre,scotland,ecosse,northern ireland
gd|Grenada|?Grenade|12.1,-61.7|
ge|?Georgia|?Géorgie|ge-tbs|
gf|French Guiana|Guyane française|4.9,-52.3|
gg|Guernsey|Guernesey|49.5,-2.5|
gh|Ghana|Ghana|gh-acc|
gi|Gibraltar|Gibraltar|gi-gib|
gl|Greenland|Groenland|gl-goh|
gm|Gambia|Gambie|13.5,-16.6|
gn|Guinea|Guinée|9.5,-13.7|
gp|Guadeloupe|Guadeloupe|16.2,-61.5|
gq|Equatorial Guinea|Guinée équatoriale|3.8,8.8|
gr|Greece|Grèce|gr-ath|
gs|South Georgia|Géorgie du Sud|-54.3,-36.5|
gt|Guatemala|Guatemala|gt-gua|
gu|Guam|Guam|gu-gum|
gw|Guinea-Bissau|Guinée-Bissau|11.9,-15.6|
gy|Guyana|Guyana|6.8,-58.2|
hk|Hong Kong|Hong Kong|hk-hkg|香港
hm|Heard and McDonald Islands|Îles Heard-et-MacDonald|-53.1,73.5|
hn|Honduras|Honduras|hn-tgu|
hr|Croatia|Croatie|hr-zag|
ht|Haiti|Haïti|ht-pap|
hu|Hungary|Hongrie|hu-bud|
id|Indonesia|Indonésie|id-jpu|印尼,印度尼西亚
ie|Ireland|Irlande|ie-dub|
il|Israel|Israël|il-tlv|
im|Isle of Man|Île de Man|im-iom|
in|India|Inde|in-bom|印度
io|British Indian Ocean Territory|Territoire britannique de l’océan Indien|-7.3,72.4|
iq|Iraq|Irak|iq-bgw|
ir|Iran|Iran|ir-thr|
is|Iceland|Islande|is-rkv|
it|Italy|Italie|it-mil|italia
je|?Jersey|?Jersey|je-jer|
jm|Jamaica|Jamaïque|jm-kin|
jo|?Jordan|Jordanie|jo-amm|
jp|Japan|Japon|jp-tyo|日本
ke|Kenya|Kenya|ke-nbo|
kg|Kyrgyzstan|Kirghizistan|kg-fru|
kh|Cambodia|Cambodge|kh-pnh|
ki|Kiribati|Kiribati|1.4,173.0|
km|Comoros|Comores|-11.7,43.2|
kn|Saint Kitts and Nevis|Saint-Christophe-et-Niévès|17.3,-62.7|
kp|North Korea|Corée du Nord|39.0,125.8|
kr|South Korea|Corée du Sud|kr-sel|korea,coree,韩国,韓國
kw|Kuwait|Koweït|kw-kwi|
ky|Cayman Islands|Îles Caïmans|ky-gcm|
kz|Kazakhstan|Kazakhstan|kz-ala|
la|Laos|Laos|la-vte|
lb|Lebanon|Liban|lb-bey|
lc|Saint Lucia|Sainte-Lucie|14.0,-61.0|
li|Liechtenstein|Liechtenstein|li-qvu|
lk|Sri Lanka|Sri Lanka|lk-cmb|
lr|Liberia|Liberia|6.3,-10.8|
ls|Lesotho|Lesotho|-29.3,27.5|
lt|Lithuania|Lituanie|lt-vno|
lu|Luxembourg|Luxembourg|lu-lux|
lv|Latvia|Lettonie|lv-rix|
ly|Libya|Libye|ly-tip|
ma|Morocco|Maroc|ma-cas|
mc|Monaco|Monaco|mc-mcm|
md|Moldova|Moldavie|md-kiv|
me|Montenegro|Monténégro|me-tgd|
mf|Saint Martin|?Saint-Martin|18.1,-63.1|
mg|Madagascar|Madagascar|mg-tnr|
mh|Marshall Islands|Îles Marshall|7.1,171.4|
mk|North Macedonia|Macédoine du Nord|mk-skp|macedonia,macedoine
ml|Mali|Mali|12.7,-8.0|
mm|Myanmar|Myanmar|mm-rgn|burma,birmanie
mn|Mongolia|Mongolie|mn-uln|
mo|Macao|Macao|mo-mfm|macau,澳门,澳門
mp|Northern Mariana Islands|Îles Mariannes du Nord|15.2,145.8|
mq|Martinique|?Martinique|14.6,-61.1|
mr|Mauritania|Mauritanie|18.1,-16.0|
ms|Montserrat|Montserrat|16.8,-62.2|
mt|Malta|Malte|mt-mla|
mu|Mauritius|?Maurice|mu-plu|ile maurice
mv|Maldives|Maldives|mv-mle|
mw|Malawi|Malawi|-14.0,33.8|
mx|Mexico|Mexique|mx-mex|
my|Malaysia|Malaisie|my-kul|马来西亚
mz|Mozambique|Mozambique|mz-mpm|
na|Namibia|Namibie|na-wdh|
nc|New Caledonia|Nouvelle-Calédonie|nc-nou|
ne|Niger|Niger|13.5,2.1|
nf|Norfolk Island|Île Norfolk|-29.0,168.0|
ng|Nigeria|Nigeria|ng-los|
ni|Nicaragua|Nicaragua|ni-mga|
nl|Netherlands|Pays-Bas|nl-ams|the netherlands,holland,hollande,荷兰
no|Norway|Norvège|no-osl|
np|Nepal|Népal|np-ktm|
nr|Nauru|Nauru|-0.5,166.9|
nu|Niue|Niue|-19.1,-169.9|
nz|New Zealand|Nouvelle-Zélande|nz-akl|
om|Oman|Oman|om-mct|
pa|Panama|Panama|pa-pty|
pe|Peru|Pérou|pe-lim|
pf|French Polynesia|Polynésie française|-17.5,-149.6|tahiti
pg|Papua New Guinea|Papouasie-Nouvelle-Guinée|pg-pom|
ph|Philippines|Philippines|ph-mnl|
pk|Pakistan|Pakistan|pk-khi|
pl|Poland|Pologne|pl-waw|
pm|Saint Pierre and Miquelon|Saint-Pierre-et-Miquelon|46.8,-56.2|
pn|Pitcairn Islands|Îles Pitcairn|-25.1,-130.1|pitcairn
pr|Puerto Rico|Porto Rico|pr-sju|
ps|Palestine|Palestine|31.9,35.2|palestinian territories
pt|Portugal|Portugal|pt-lis|
pw|Palau|Palaos|7.3,134.5|
py|Paraguay|Paraguay|py-asu|
qa|Qatar|Qatar|qa-doh|
re|?Réunion|La Réunion|re-run|
ro|Romania|Roumanie|ro-buh|
rs|Serbia|Serbie|rs-beg|
ru|Russia|Russie|ru-mow|russian federation,俄罗斯
rw|Rwanda|Rwanda|rw-kgl|
sa|Saudi Arabia|Arabie saoudite|sa-ruh|
sb|Solomon Islands|Îles Salomon|-9.4,160.0|
sc|Seychelles|Seychelles|-4.6,55.5|
sd|Sudan|Soudan|sd-krt|
se|Sweden|Suède|se-sto|
sg|Singapore|Singapour|sg-sin|新加坡
sh|Saint Helena|Sainte-Hélène|-15.9,-5.7|
si|Slovenia|Slovénie|si-lju|
sj|Svalbard|Svalbard|no-lyr|
sk|Slovakia|Slovaquie|sk-bts|
sl|Sierra Leone|Sierra Leone|8.5,-13.2|
sm|San Marino|Saint-Marin|sm-sai|
sn|Senegal|Sénégal|sn-dkr|
so|Somalia|Somalie|2.0,45.3|
sr|Suriname|Suriname|sr-pbm|
ss|South Sudan|Soudan du Sud|4.8,31.6|
st|Sao Tome and Principe|Sao Tomé-et-Principe|0.3,6.7|sao tome
sv|El Salvador|?Salvador|sv-sal|
sx|Sint Maarten|Sint Maarten|18.0,-63.1|
sy|Syria|Syrie|sy-dam|
sz|Eswatini|Eswatini|-26.3,31.1|swaziland
tc|Turks and Caicos Islands|Îles Turques-et-Caïques|21.8,-72.3|turks and caicos
td|?Chad|Tchad|12.1,15.0|
tf|French Southern Territories|Terres australes françaises|-49.4,70.2|
tg|Togo|Togo|6.1,1.2|
th|Thailand|Thaïlande|th-bkk|泰国
tj|Tajikistan|Tadjikistan|tj-dyu|
tk|Tokelau|Tokelau|-9.2,-171.8|
tl|Timor-Leste|Timor oriental|-8.6,125.6|east timor
tm|Turkmenistan|Turkménistan|tm-asb|
tn|Tunisia|Tunisie|tn-tun|
to|Tonga|Tonga|-21.1,-175.2|
tr|Turkey|Turquie|tr-ist|turkiye,土耳其
tt|Trinidad and Tobago|Trinité-et-Tobago|tt-pos|trinidad
tv|Tuvalu|Tuvalu|-8.5,179.2|
tw|Taiwan|Taïwan|tw-tpe|台湾,台灣
tz|Tanzania|Tanzanie|tz-dar|
ua|Ukraine|Ukraine|ua-iev|
ug|Uganda|Ouganda|ug-ebb|
um|US Outlying Islands|Îles mineures éloignées des États-Unis|19.3,166.6|
us|United States|États-Unis|us-nyc|usa,united states of america,美国,美國
uy|Uruguay|Uruguay|uy-mvd|
uz|Uzbekistan|Ouzbékistan|uz-tas|
va|Vatican City|Vatican|41.9,12.5|vatican
vc|Saint Vincent and the Grenadines|Saint-Vincent-et-les-Grenadines|13.2,-61.2|saint vincent
ve|Venezuela|Venezuela|ve-ccs|
vg|British Virgin Islands|Îles Vierges britanniques|18.4,-64.6|tortola
vi|US Virgin Islands|Îles Vierges des États-Unis|18.3,-64.9|
vn|Vietnam|Viêt Nam|vn-sgn|越南
vu|Vanuatu|Vanuatu|-17.7,168.3|
wf|Wallis and Futuna|Wallis-et-Futuna|-13.3,-176.2|
ws|Samoa|Samoa|-13.8,-171.8|
xk|Kosovo|Kosovo|42.7,21.2|
ye|Yemen|Yémen|ye-sah|
yt|Mayotte|Mayotte|-12.8,45.2|
za|South Africa|Afrique du Sud|za-jnb|
zm|Zambia|Zambie|zm-lun|
zw|Zimbabwe|Zimbabwe|zw-hre|
"""


def fold(text):
    text = text.translate(str.maketrans("øłıđØŁ", "olidOL")).replace("ß", "ss")
    plain = "".join(c for c in unicodedata.normalize("NFD", text) if not unicodedata.combining(c)).lower()
    return " ".join("".join(c if c.isalnum() else " " for c in plain).split())


def is_position(text):
    parts = text.split(",")
    return len(parts) == 2 and all(p.strip().lstrip("-").replace(".", "", 1).isdigit() for p in parts)


def main(cities_file, airports_file):
    known, largest = {}, {}
    for feature in json.loads(Path(cities_file).read_text())["features"]:
        p = feature["properties"]
        zone = p.get("TIMEZONE") or ""
        if "/" in zone and p["POP_MAX"] > largest.get(zone, (0,))[0]:
            largest[zone] = (p["POP_MAX"], p["LATITUDE"], p["LONGITUDE"])
        for name in {fold(p[k]) for k in ("NAME", "NAMEASCII", "NAMEALT") if p.get(k)}:
            known.setdefault((p["ISO_A2"].lower(), name), []).append(p)
    airports = {}
    with open(airports_file, newline="") as file:
        for row in csv.DictReader(file):
            if row["iata_code"]:
                airports[row["iata_code"].lower()] = (row["iso_country"].lower(), float(row["latitude_deg"]), float(row["longitude_deg"]))

    places, lines, seen = {}, [], set()

    def add(code, english, french, region, where, others):
        assert len(code) == 6 and not code.endswith("xxx") and code not in seen, code
        seen.add(code)
        places[code] = where
        lines.append("|".join([code, english, french, region, f"{where[0]:.1f}", f"{where[1]:.1f}", ",".join(others)]))

    for line in CITIES.split("\n"):
        if not line:
            continue
        code, english, french, region, *rest = line.split("|")
        where = None
        if rest and is_position(rest[0]):
            where = tuple(float(x) for x in rest.pop(0).split(","))
        others = [x for x in ",".join(rest).split(",") if x]
        if where is None:
            found = known.get((code[:2], fold(english)), [])
            found = [p for p in found if not region or region in (p.get("ADM1NAME") or "") or STATE_NAMES.get(region) == p.get("ADM1NAME")]
            if found:
                best = max(found, key=lambda p: p["POP_MAX"])
                where = (best["LATITUDE"], best["LONGITUDE"])
                airport = airports.get(code[3:])
                if airport and airport[0] == code[:2] and abs(airport[1] - where[0]) + abs(airport[2] - where[1]) > 1.5:
                    print("far from its airport:", code, english, where, airport)
            elif airports.get(code[3:], ("",))[0] == code[:2]:
                where = airports[code[3:]][1:]
                print("from its airport:", code, english, tuple(round(x, 1) for x in where))
            else:
                sys.exit(f"Nobody knows where {code} {english} is")
        add(code, english, french, region, where, others)
    def where_is(text):
        return tuple(float(x) for x in text.split(",")) if is_position(text) else places[text]

    states = []
    for line in STATES.strip().split("\n"):
        head, english, french, where = line.split("|")
        country, short, code = head.split()
        add(f"{country}-{code}", english, french, "", where_is(where), [])
        if short != "-":
            states.append(f"{country} {short.lower()} {country}-{code}")
    # The two whose name says the city as well.
    states += ["us ny us-nyc", "us dc us-was"]
    countries = []
    for line in COUNTRIES.strip().split("\n"):
        code, english, french, where, others = line.split("|")
        position = where_is(where)
        main_city = where if where in places else ""
        countries.append("|".join([code, english, french, f"{position[0]:.1f}", f"{position[1]:.1f}", main_city, others]))
    # A code that exists only as a name of a country would be a hole.
    assert {code[:2] for code in places} <= {line[:2] for line in countries}

    # Where most people of a time zone are. `Places.rough` has better ones for the large zones.
    for new, old in (("Asia/Kolkata", "Asia/Calcutta"), ("Asia/Ho_Chi_Minh", "Asia/Saigon"), ("Europe/Kiev", "Europe/Kyiv"), ("Asia/Yangon", "Asia/Rangoon"),
                     ("Asia/Kathmandu", "Asia/Katmandu"), ("America/Nuuk", "America/Godthab")):
        for one, other in ((new, old), (old, new)):
            if one in largest:
                largest.setdefault(other, largest[one])
    # Natural Earth has cities of other countries in these. They are in `Places.rough` anyway.
    for zone in ("Australia/Sydney", "Europe/Athens"):
        largest.pop(zone, None)
    zones = [f"{zone}|{where[1]:.1f}|{where[2]:.1f}" for zone, where in sorted(largest.items())]

    out = Path(__file__).parent.parent / "Core/Sources/LoopwayCore/PlaceTable.swift"
    text = lambda name, about, rows: f'/// {about}\nlet {name} = """\n' + "\n".join(f"    {row}" for row in rows) + '\n    """\n'
    out.write_text(
        "// Made by tools/places.py. Don't change it by hand.\n\n"
        + text("cityText", "code|English|French|state|latitude|longitude|other names", sorted(lines))
        + "\n" + text("stateText", "country, its short name for a state, code", states)
        + "\n" + text("countryText", "code|English|French|latitude|longitude|main city|other names", countries)
        + "\n" + text("zoneText", "time zone|latitude|longitude", zones)
    )
    print(len(lines), "places,", len(countries), "countries")


STATE_NAMES = {line.split()[1]: line.split("|")[1].lstrip("?") for line in STATES.strip().split("\n") if line.startswith("us")}
STATE_NAMES |= {"NY": "New York", "WA": "Washington", "LA": "Louisiana"}

if __name__ == "__main__":
    main(*sys.argv[1:3])
