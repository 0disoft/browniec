if(NOT TARGET Brownie::brownie)
  add_library(Brownie::brownie SHARED IMPORTED)
  set_target_properties(Brownie::brownie PROPERTIES
    IMPORTED_LOCATION "${CMAKE_CURRENT_LIST_DIR}/../../libbrownie.so.3"
    INTERFACE_INCLUDE_DIRECTORIES "${CMAKE_CURRENT_LIST_DIR}/../../../include")
endif()
