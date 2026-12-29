public func main(argc : int, argv : **char) : int {
    var app=ui_media::MediaApp.make()
    return unsafe(run_titled(&mut app,argc,argv,"Media"))
}
