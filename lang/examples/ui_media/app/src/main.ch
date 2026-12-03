public func main(argc : int, argv : **char) : int {
    var app=ui_media::MediaApp.make()
    return run(&mut app,argc,argv)
}
