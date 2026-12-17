"""Canonical ABI 3 deployment domains. The SDK builder checks the Fairy C copy."""
SCHEMA = 'brownie.deployment/1'
FUEL = 'fuel/2'
VERIFIER = 'scalar/1'


def prefix(project: bool, bits: int) -> str:
    profile = 'project/1' if project else VERIFIER + '|main::evaluate'
    return f'{SCHEMA}|{profile}|i{bits}|pure|{FUEL}|'


def fairy_domains() -> str:
    return f'''    let ref u8[] prefix=if(record_input){{
        b"brownie.record/1|packed-le|main::evaluate|pure|fuel/3|"
    }}else if(kind==17){{
        b"{prefix(True, 32)}"
    }}else if(kind==25){{
        b"{prefix(True, 64)}"
    }}else if(tag==1){{
        b"{prefix(False, 32)}"
    }}else{{
        b"{prefix(False, 64)}"
    }};
'''


if __name__ == '__main__':
    print(fairy_domains(), end='')

BYTE_SCHEMA = 'brownie.deployment/2'
BYTE_FUEL = 'byte-fuel/1'
BYTE_VERIFIER = 'bytes/1'
BYTE_PREFIX = f'{BYTE_SCHEMA}|{BYTE_VERIFIER}|main::evaluate|i32|pure|{BYTE_FUEL}|'
