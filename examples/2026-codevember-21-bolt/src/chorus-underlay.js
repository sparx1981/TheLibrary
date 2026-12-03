// The Italian underlay in Ricordi 42312, pp. 192–201. Positions are
// forty-eighths of a bar, so dotted and triplet attacks stay exact on a seek.
// A leading dash carries a vowel over the next pitch. Spellings here describe
// sung sounds (e.g. "ke" for che), including the joined vowels between words.
const bars = [
  '36:va 45:pen',
  '0:sye 12:ro 21:sul 24:a 36:li 45:do',
  '0:ra 4:-a 8:-a 12:te 36:va 45:ti',
  '0:po 12:sa 21:sui 24:kli 33:-i 36:vi 45:sui',
  '0:kol 12:li 36:o 45:veo',
  '0:let 12:tsa 21:no 24:te 36:pi 45:dee',
  '0:mol 4:-o 8:-o 12:li 36:lau 45:re',
  '0:dol 4:-o 8:-o 12:chi 16:-i 20:del 24:swo 36:lo 40:-o 44:na',
  '0:tal 36:del 45:jor',
  '0:da 12:no 16:-o 20:le 24:ri 36:ve 40:-e 44:sa',
  '0:lu 9:-u 12:ta 36:di 45:si',
  '0:on 12:ne 21:le 24:tor 28:-o 32:-o 36:ri 40:at 44:ter',
  '0:ra 9:-a 12:te 36:o 45:mia',
  '0:pa 12:tria 21:si 24:bel 36:lae 45:per',
  '0:du 4:-u 8:-u 12:ta 36:o 45:mem',
  '0:bran 4:-a 8:-a 12:tsa 16:-a 20:si 24:ka 36:rae 40:-e 44:fa',
  '0:tal 36:ar 45:pa',
  '0:dor 12:dei 21:fa 24:ti 36:di 40:-i 44:chi',
  '0:va 12:-a 16:-a 20:-a 24:ti 40:per 44:ke',
  '0:mu 12:ta 21:dal 24:sa 36:li 45:che',
  '0:pen 12:di 36:le 45:me',
  '0:mo 12:rie 21:nel 24:pet 36:to 40:-o 44:rak',
  '0:chen 12:-e 16:-e 20:-e 24:di 40:chi 44:fa',
  '0:vel 12:la 21:del 24:tem 36:po 40:-o 44:ke',
  '0:fu 36:o 45:si',
  '0:mi 12:le 21:di 24:so 36:li 45:maai',
  '0:fa 24:ti 36:traj 45:jiun',
  '0:swo 12:no 21:di 24:kru 36:do 45:la',
  '0:men 12:to 36:o 45:ti',
  '0:spi 12:riil 21:si 24:gno 36:reun 45:kon',
  '0:chen 4:-e 8:-e 12:to 36:ke 45:nein',
  '0:fon 4:-o 8:-o 12:daal 16:-a 20:pa 24:ti 36:re 40:-e 44:vir',
  '0:tu 12:ke 21:nein 24:fon 36:daal 45:pa',
  '0:ti 24:-i 28:-i 32:-i 36:re 40:-e 44:vir',
  '0:tu 12:ke 21:nein 24:fon 36:daal 45:pa',
  '0:ti 24:-i 28:-i 32:-i 36:re 40:-e 44:vir',
  '0:tu 12:al 21:pa 24:ti 36:re 45:vir',
  '0:tu',
].map(bar => bar.split(' ').map(entry => {
  const [slot, sound] = entry.split(':');
  return {slot:Number(slot), sound};
}));

export function syllableAt(cycle) {
  const tick = Math.round(cycle*48);
  const bar = Math.floor(tick/48), slot = tick%48;
  return bars[bar-11]?.findLast(entry => entry.slot <= slot)?.sound;
}
