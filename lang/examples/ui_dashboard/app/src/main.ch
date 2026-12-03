public func main(argc : int, argv : **char) : int {
    var app=ui_dashboard::DashboardApp.make()
    return run(&mut app,argc,argv)
}
