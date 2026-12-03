public func main(argc : int, argv : **char) : int {
    var app=ui_chat::ChatApp.make()
    return run(&mut app,argc,argv)
}
