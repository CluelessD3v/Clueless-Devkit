event Roll = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event Rolled = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: (Face: u8(1..6)),
}
