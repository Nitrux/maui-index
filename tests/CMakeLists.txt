find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS Test)
add_executable(previewtest previewtest.cpp
    ../src/controllers/filepreviewer.cpp
    ../src/controllers/dirinfo.cpp)
target_include_directories(previewtest PRIVATE ../src)
target_link_libraries(previewtest PRIVATE Qt6::Test Qt6::Gui Qt6::Concurrent
    MauiKit4::FileBrowsing KF6::KIOFileWidgets)
add_test(NAME previewtest COMMAND previewtest)
set_tests_properties(previewtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

add_executable(sharedfilestest sharedfilestest.cpp ../src/controllers/sharedfiles.cpp)
target_include_directories(sharedfilestest PRIVATE ../src)
target_link_libraries(sharedfilestest PRIVATE MauiKit::ShareStorage Qt6::Test)
add_test(NAME sharedfilestest COMMAND sharedfilestest)
