event Request = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event Loaded = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: (Coins: f64),
}
