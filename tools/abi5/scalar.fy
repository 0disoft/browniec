module scalar;

pub fn bool unsigned_type(u8 t){return t==5 || t==6 || (t>=10 && t<=12);}
pub fn bool fits(i64 n,u8 t){
    if(t==2){return n>=0 && n<=1;}
    if(t==3){return n>=-128 && n<=127;}
    if(t==4){return n>=-32768 && n<=32767;}
    if(t==1){return n>=-2147483648 && n<=2147483647;}
    if(t==10){return n>=0 && n<=255;}
    if(t==5){return n>=0 && n<=65535;}
    if(t==11){return n>=0 && n<=4294967295;}
    return t==6 || t==9 || t==12;
}
pub fn usize bits(u8 t){
    if(t==3 || t==10){return 8;}
    if(t==4 || t==5){return 16;}
    if(t==1 || t==11){return 32;}
    return 64;
}
pub fn bool view(u8 tag){return tag>=13 && tag<=15;}
pub fn bool widens(u8 from,u8 to){
    return bits(to)>=bits(from) && (unsigned_type(from)==unsigned_type(to) ||
        (unsigned_type(from) && bits(to)>bits(from)));
}
