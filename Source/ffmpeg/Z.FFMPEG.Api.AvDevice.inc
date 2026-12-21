type
  Tfn_avdevice_version = function: Cardinal; cdecl;
  Tfn_avdevice_configuration = function: PAnsiChar; cdecl;
  Tfn_avdevice_license = function: PAnsiChar; cdecl;
  Tfn_avdevice_register_all = procedure; cdecl;
  Tfn_avdevice_list_input_sources = function(device: PAVInputFormat; device_name: PAnsiChar; device_options: PAVDictionary; device_list: PPAVDeviceInfoList): Integer; cdecl;
  Tfn_avdevice_free_list_devices = procedure(device_list: PPAVDeviceInfoList); cdecl;
  Tfn_avdevice_list_output_sinks = function(device: PAVOutputFormat; device_name: PAnsiChar; device_options: PAVDictionary; device_list: PPAVDeviceInfoList): Integer; cdecl;

var
  avdevice_version: Tfn_avdevice_version;
  avdevice_configuration: Tfn_avdevice_configuration;
  avdevice_license: Tfn_avdevice_license;
  avdevice_register_all: Tfn_avdevice_register_all;
  avdevice_list_input_sources: Tfn_avdevice_list_input_sources;
  avdevice_free_list_devices: Tfn_avdevice_free_list_devices;
  avdevice_list_output_sinks: Tfn_avdevice_list_output_sinks;
