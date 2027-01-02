find_package(Qt6 ${REQUIRED_QT_VERSION} REQUIRED COMPONENTS Test)
add_executable(safefoldertest safefoldertest.cpp)
target_compile_options(safefoldertest PRIVATE -fexceptions -UQT_NO_CAST_FROM_ASCII)
add_dependencies(safefoldertest index-safefolder-test)
target_compile_definitions(safefoldertest PRIVATE INDEX_SAFE_HELPER="$<TARGET_FILE:index-safefolder-test>")
target_link_libraries(safefoldertest PRIVATE Qt6::Test Qt6::Gui index-safefolder-client)
find_program(INDEX_DBUS_RUN_SESSION dbus-run-session)
if(INDEX_DBUS_RUN_SESSION)
    set(safe_test_bus ${INDEX_DBUS_RUN_SESSION} -- ${CMAKE_COMMAND} -E env INDEX_TEST_PRIVATE_BUS=1)
endif()
add_test(NAME safefoldertest COMMAND ${safe_test_bus} $<TARGET_FILE:safefoldertest>)
option(INDEX_TEST_APPARMOR "Exercise Safe Folder under the installed nitrux-index profile" ON)
if(INDEX_TEST_APPARMOR)
    find_program(INDEX_AA_EXEC aa-exec REQUIRED)
    add_test(NAME safefolder_apparmor COMMAND ${safe_test_bus}
        ${INDEX_AA_EXEC} -p nitrux-index -- $<TARGET_FILE:safefoldertest>)
    set_tests_properties(safefolder_apparmor PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;INDEX_REQUIRE_FUSE=1")
endif()
set_tests_properties(safefoldertest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

add_executable(previewtest previewtest.cpp
    ../src/controllers/filepreviewer.cpp
    ../src/controllers/dirinfo.cpp)
target_include_directories(previewtest PRIVATE ../src)
target_link_libraries(previewtest PRIVATE Qt6::Test Qt6::Gui Qt6::Concurrent Qt6::Qml
    MauiKit4::FileBrowsing KF6::KIOFileWidgets)
add_test(NAME previewtest COMMAND previewtest)
set_tests_properties(previewtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

add_executable(sharedfilestest sharedfilestest.cpp ../src/controllers/sharedfiles.cpp)
target_include_directories(sharedfilestest PRIVATE ../src)
target_link_libraries(sharedfilestest PRIVATE MauiKit::ShareStorage MauiKit4 MauiKit4::FileBrowsing KF6::I18n Qt6::Gui Qt6::Test)
add_test(NAME sharedfilestest COMMAND sharedfilestest)
set_tests_properties(sharedfilestest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")

add_executable(flingtest flingtest.cpp)
target_link_libraries(flingtest PRIVATE MauiKit4::FileBrowsing Qt6::Quick Qt6::Network Qt6::Test)
add_test(NAME flingtest COMMAND flingtest)
set_tests_properties(flingtest PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software")
