event Look = {
    from: Client,
    type: Reliable,
    call: SingleSync,
    data: (Character: Instance.Model?, Pitch: i16, Yaw: i16),
}
