public func main(argc : int, argv : **char) : int {
    var app=ui_chat::ChatApp.make()
    return unsafe(run_titled(&mut app,argc,argv,"Chat"))
}
