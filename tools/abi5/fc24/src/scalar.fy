export unsigned_type(t: u8) -> bool{return t==5 || t==6 || (t>=10 && t<=12)}
export fits(n: i64,t: u8) -> bool{
    if(t==2){return n>=0 && n<=1}
    if(t==3){return n>=-128 && n<=127}
    if(t==4){return n>=-32768 && n<=32767}
    if(t==1){return n>=-2147483648 && n<=2147483647}
    if(t==10){return n>=0 && n<=255}
    if(t==5){return n>=0 && n<=65535}
    if(t==11){return n>=0 && n<=4294967295}
    return t==6 || t==9 || t==12
}
export bits(t: u8) -> usize{
    if(t==3 || t==10){return 8}
    if(t==4 || t==5){return 16}
    if(t==1 || t==11){return 32}
    return 64
}
export view(tag: u8) -> bool{return tag>=13 && tag<=15}
export widens(from: u8,to: u8) -> bool{
    return bits(to)>=bits(from) && (unsigned_type(from)==unsigned_type(to) ||
        (unsigned_type(from) && bits(to)>bits(from)))
}
