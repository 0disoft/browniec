use brownie6::cross::{inspect, Grant, Plan};
fn main() {
    let generation = 9007199254740993;
    assert!(matches!(inspect(2), Err(2)));
    let proof = inspect(1).unwrap();
    let mut grant = Grant {
        proof,
        generation,
        deadline_ms: 5000,
    };
    grant.proof.features = 4;
    assert!(matches!(Plan::approve(&grant), Err(2)));
    grant.proof = proof;
    grant.proof.fuel -= 1;
    assert!(matches!(Plan::approve(&grant), Err(5)));
    grant.proof = proof;
    let mut p = Plan::approve(&grant).unwrap();
    println!(
        "{} {} {} {}",
        std::str::from_utf8(&proof.digest).unwrap(),
        proof.target,
        proof.fuel,
        proof.memory
    );
    for line in std::io::stdin().lines() {
        let line = line.unwrap();
        let v: Vec<_> = line.split_whitespace().collect();
        let packet: Vec<_> = v[3]
            .as_bytes()
            .chunks_exact(2)
            .map(|p| u8::from_str_radix(std::str::from_utf8(p).unwrap(), 16).unwrap())
            .collect();
        let e = p.run(v[0].parse().unwrap(), &packet, v[1] == "1", v[2] == "1");
        println!(
            "{} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {}",
            e.generation,
            e.status,
            e.tag,
            e.reason,
            e.winner,
            e.spent,
            e.consumed,
            e.completed,
            e.produced,
            e.error,
            e.field,
            e.offset,
            e.first_tag,
            e.first_fuel,
            e.second_tag,
            e.second_fuel
        );
    }
    p.revoke().unwrap();
    assert_eq!(p.run(generation, &[], false, false).status, 7);
}
