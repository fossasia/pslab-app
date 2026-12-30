
use anyhow::{anyhow, Result};
use flutter_rust_bridge::frb;
use lazy_static::lazy_static;
use std::collections::VecDeque;
use std::sync::Mutex;

#[cfg(not(target_family = "wasm"))]
use std::sync::Arc;
#[cfg(not(target_family = "wasm"))]
use std::thread;
#[cfg(not(target_family = "wasm"))]
use std::time::Duration;
#[cfg(not(target_family = "wasm"))]
use std::io::{Read, Write};
#[cfg(not(target_family = "wasm"))]
use std::net::TcpStream;
#[cfg(not(target_family = "wasm"))]
use tungstenite::{stream::MaybeTlsStream, Message, WebSocket};

#[cfg(all(not(target_family = "wasm"), not(target_os = "ios")))]
use rusb::{
    request_type, DeviceHandle, Direction, GlobalContext, Recipient, RequestType, TransferType,
    UsbContext,
};

#[cfg(all(not(target_family = "wasm"), not(target_os = "ios")))]
lazy_static! {
    pub static ref USB_HANDLE: Mutex<Option<Arc<DeviceHandle<GlobalContext>>>> = Mutex::new(None);
    static ref EP_IN: Mutex<u8> = Mutex::new(0);
    static ref EP_OUT: Mutex<u8> = Mutex::new(0);
    static ref INTERFACE_ID: Mutex<u8> = Mutex::new(0);
    static ref ANDROID_RX_BUFFER: Mutex<VecDeque<u8>> = Mutex::new(VecDeque::new());
    static ref ANDROID_RUN_THREAD: Mutex<bool> = Mutex::new(false);
}

#[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
lazy_static! {
    static ref SERIAL_PORT: Mutex<Option<Box<dyn serialport::SerialPort>>> = Mutex::new(None);
}

#[cfg(not(target_family = "wasm"))]
lazy_static! {
    static ref WIFI_WS_STREAM: Mutex<Option<WebSocket<MaybeTlsStream<TcpStream>>>> = Mutex::new(None);
    static ref WIFI_WS_RX_BUFFER: Mutex<VecDeque<u8>> = Mutex::new(VecDeque::new());
}

#[cfg(target_family = "wasm")]
lazy_static! {
    static ref WEB_RX_BUFFER: Mutex<VecDeque<u8>> = Mutex::new(VecDeque::new());
    static ref WEB_TX_BUFFER: Mutex<VecDeque<u8>> = Mutex::new(VecDeque::new());
}

pub fn init_desktop(vid: u16, pid: u16) -> Result<()> {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        let ports = serialport::available_ports().map_err(|e| anyhow!("Failed to list ports: {}", e))?;
        let mut target_port_name = None;

        for p in ports {
            if let serialport::SerialPortType::UsbPort(info) = p.port_type {
                if info.vid == vid && info.pid == pid {
                    target_port_name = Some(p.port_name);
                    break;
                }
            }
        }

        let port_name = target_port_name.ok_or_else(|| anyhow!("PSLab device not found."))?;

        let mut port = serialport::new(port_name, 1_000_000)
            .timeout(Duration::from_millis(100))
            .open()
            .map_err(|e| anyhow!("Failed to open Serial port: {}", e))?;

        port.write_data_terminal_ready(true).unwrap_or(());
        let _ = port.clear(serialport::ClearBuffer::All);

        *SERIAL_PORT.lock().unwrap() = Some(port);
        Ok(())
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = (vid, pid);
        Err(anyhow!("Desktop USB init not supported on this platform"))
    }
}

#[frb(sync)]
pub fn init_labrador_desktop() -> Result<()> {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        let context = GlobalContext::default();
        let handle = context
            .open_device_with_vid_pid(0x03EB, 0xBA94)
            .ok_or_else(|| anyhow!("EspoTek Labrador not found on USB bus"))?;

        let _ = handle.set_auto_detach_kernel_driver(true);
        handle
            .claim_interface(0)
            .map_err(|e| anyhow!("Failed to claim interface 0: {}", e))?;

        if let Ok(_) = handle.claim_interface(2) {
            let _ = handle.set_alternate_setting(2, 1);
        }

        *USB_HANDLE.lock().unwrap() = Some(Arc::new(handle));
        Ok(())
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        Err(anyhow!("Desktop init called on non-desktop platform"))
    }
}

#[frb(sync)]
pub fn get_available_ports() -> Vec<String> {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        let mut port_names = Vec::new();
        if let Ok(ports) = serialport::available_ports() {
            for p in ports {
                if let serialport::SerialPortType::UsbPort(info) = p.port_type {
                 if (info.vid == 0x10C4 && info.pid == 0xEA60)
                     || (info.vid == 1240 && info.pid == 223)
                     || (info.vid == 0xCAFE)
                 {
                     port_names.push(p.port_name);
                 }
                }
            }
        }
        if let Ok(context) = rusb::Context::new() {
            if let Ok(devices) = context.devices() {
                for device in devices.iter() {
                    if let Ok(desc) = device.device_descriptor() {
                        if desc.vendor_id() == 0x03EB && desc.product_id() == 0xBA94 {
                            port_names.push("USB_LABRADOR".to_string());
                            break;
                        }
                    }
                }
            }
        }
        port_names
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        vec![]
    }
}

pub fn init_desktop_by_port(port_name: String) -> Result<()> {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        let mut port = serialport::new(port_name, 1_000_000)
            .timeout(Duration::from_millis(100))
            .open()
            .map_err(|e| anyhow!("Failed to open Serial port: {}", e))?;

        port.write_data_terminal_ready(true).unwrap_or(());
        let _ = port.clear(serialport::ClearBuffer::All);

        *SERIAL_PORT.lock().unwrap() = Some(port);
        Ok(())
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = port_name;
        Err(anyhow!("Desktop USB init not supported on this platform"))
    }
}

pub fn init_android(fd: i32) -> Result<()> {
    #[cfg(target_os = "android")]
    {
        use std::os::unix::io::RawFd;

        unsafe {
            extern "C" {
                fn libusb_set_option(ctx: *mut std::ffi::c_void, option: i32) -> i32;
            }
            libusb_set_option(std::ptr::null_mut(), 2);
        }

        let context = GlobalContext::default();
        let handle = unsafe { context.open_device_with_fd(fd as RawFd) }
            .map_err(|e| anyhow!("Failed to open Android FD: {}", e))?;
        let desc = handle.device().device_descriptor()?;
        if desc.vendor_id() == 0x03EB && (desc.product_id() == 0xBA94 || desc.product_id() == 0x2FE4) {
            let _ = handle.set_auto_detach_kernel_driver(true);
            let _ = handle.claim_interface(0);
            if desc.product_id() == 0xBA94 {
                if let Ok(_) = handle.claim_interface(2) {
                    let _ = handle.set_alternate_setting(2, 1);
                }
            }
            *USB_HANDLE.lock().unwrap() = Some(Arc::new(handle));
            return Ok(());
        }

        setup_device(handle)
    }
    #[cfg(not(target_os = "android"))]
    {
        let _ = fd;
        Err(anyhow!("Android USB init is only supported on Android OS"))
    }
}

#[cfg(target_os = "android")]
fn setup_device(handle: DeviceHandle<GlobalContext>) -> Result<()> {
    let device = handle.device();
    let desc = device
        .device_descriptor()
        .map_err(|e| anyhow!("Failed to get device descriptor: {}", e))?;

    let config = device
        .active_config_descriptor()
        .map_err(|e| anyhow!("Failed to get config: {}", e))?;

    let is_v6_cp210x = desc.vendor_id() == 0x10C4 && desc.product_id() == 0xEA60;
    let is_cdc_acm = desc.vendor_id() == 1240 || desc.vendor_id() == 0xCAFE;

    let mut ep_in = 0;
    let mut ep_out = 0;
    let mut data_interface_num = 0;
    for interface in config.interfaces() {
        for interface_desc in interface.descriptors() {
            let mut temp_in = 0;
            let mut temp_out = 0;

            for endpoint in interface_desc.endpoint_descriptors() {
                if endpoint.transfer_type() == TransferType::Bulk {
                    if endpoint.direction() == Direction::In {
                        temp_in = endpoint.address();
                    } else if endpoint.direction() == Direction::Out {
                        temp_out = endpoint.address();
                    }
                }
            }
            if temp_in != 0 && temp_out != 0 {
                ep_in = temp_in;
                ep_out = temp_out;
                data_interface_num = interface.number();
                break;
            }
        }
        if ep_in != 0 && ep_out != 0 {
            break;
        }
    }

    if ep_in == 0 || ep_out == 0 {
        return Err(anyhow!("Could not find required Bulk Endpoints"));
    }

    let _ = handle.set_auto_detach_kernel_driver(true);
    if is_cdc_acm {
        let _ = handle.claim_interface(0);
    }

    handle
        .claim_interface(data_interface_num)
        .map_err(|e| anyhow!("Failed to claim data interface: {}", e))?;

    let timeout = Duration::from_millis(100);

    if is_v6_cp210x {
        let req_type = request_type(Direction::Out, RequestType::Vendor, Recipient::Device);

        handle.write_control(req_type, 0x00, 0x0001, data_interface_num as u16, &[], timeout)?;

        let baud: u32 = 1_000_000;
        let baud_bytes = baud.to_le_bytes();
        handle.write_control(req_type, 0x1E, 0, data_interface_num as u16, &baud_bytes, timeout)?;

        handle.write_control(req_type, 0x03, 0x0800, data_interface_num as u16, &[], timeout)?;

        let flow_off: [u8; 16] = [
            0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x20,
            0x00, 0x00,
        ];
        handle.write_control(req_type, 0x13, 0, data_interface_num as u16, &flow_off, timeout)?;

        handle.write_control(req_type, 0x07, 0x0000, data_interface_num as u16, &[], timeout)?;
    } else if is_cdc_acm {
        let req_type = request_type(Direction::Out, RequestType::Class, Recipient::Interface);

        let mut line_coding = vec![];
        line_coding.extend_from_slice(&1_000_000u32.to_le_bytes());
        line_coding.push(0x00);
        line_coding.push(0x00);
        line_coding.push(0x08);
        let _ = handle.write_control(req_type, 0x20, 0, 0, &line_coding, timeout);
        let _ = handle.write_control(req_type, 0x22, 0x03, 0, &[], timeout);
    }

    let handle_arc = Arc::new(handle);
    *USB_HANDLE.lock().unwrap() = Some(handle_arc.clone());
    *EP_IN.lock().unwrap() = ep_in;
    *EP_OUT.lock().unwrap() = ep_out;
    *INTERFACE_ID.lock().unwrap() = data_interface_num;

    *ANDROID_RUN_THREAD.lock().unwrap() = true;
    let reader_handle = handle_arc.clone();
    let ep_in_clone = ep_in;
    thread::spawn(move || {
        let mut buf = vec![0u8; 1024];
        while *ANDROID_RUN_THREAD.lock().unwrap() {
            match reader_handle.read_bulk(ep_in_clone, &mut buf, Duration::from_millis(50)) {
                Ok(len) if len > 0 => {
                    if let Ok(mut rx_buf) = ANDROID_RX_BUFFER.lock() {
                        rx_buf.extend(&buf[0..len]);
                        if rx_buf.len() > 5_000_000 { rx_buf.clear(); }
                    }
                }
                _ => {}
            }
        }
    });

    Ok(())
}
#[frb(sync)]
pub fn set_baud_rate(baud_rate: u32) -> Result<()> {
    #[cfg(target_os = "android")]
    {
        if let Some(handle) = USB_HANDLE.lock().unwrap().as_ref() {
            let interface_num = *INTERFACE_ID.lock().unwrap();
            let desc = handle.device().device_descriptor().unwrap();
            let is_cdc_acm = desc.vendor_id() == 1240 || desc.vendor_id() == 0x2E8A;

            if is_cdc_acm {
                let req_type = request_type(Direction::Out, RequestType::Class, Recipient::Interface);
                let mut line_coding = vec![];
                line_coding.extend_from_slice(&baud_rate.to_le_bytes());
                line_coding.push(0x00);
                line_coding.push(0x00);
                line_coding.push(0x08);

                let _ = handle.write_control(req_type, 0x20, 0, interface_num as u16, &line_coding, Duration::from_millis(100));
            } else {
                let req_type = request_type(Direction::Out, RequestType::Vendor, Recipient::Device);
                let baud_bytes = baud_rate.to_le_bytes();

                let _ = handle.write_control(req_type, 0x1E, 0, interface_num as u16, &baud_bytes, Duration::from_millis(100));
            }
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Some(port) = SERIAL_PORT.lock().unwrap().as_mut() {
            port.set_baud_rate(baud_rate).map_err(|e| anyhow!("Failed to set baud rate: {}", e))?;
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(not(any(target_os = "android", target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = baud_rate;
        Ok(())
    }
}

#[frb(sync)]
pub fn set_dtr(state: bool) -> Result<()> {
    #[cfg(target_os = "android")]
    {
        if let Some(handle) = USB_HANDLE.lock().unwrap().as_ref() {
            if let Ok(desc) = handle.device().device_descriptor() {
                if desc.vendor_id() == 0x03EB && desc.product_id() == 0xBA94 {
                    return Ok(());
                }
            }
            let interface_num = *INTERFACE_ID.lock().unwrap();
            let desc = handle.device().device_descriptor().unwrap();
            let is_cdc_acm = desc.vendor_id() == 1240 || desc.vendor_id() == 0x2E8A;

            if is_cdc_acm {
                let req_type = request_type(Direction::Out, RequestType::Class, Recipient::Interface);
                let val = if state { 0x01 } else { 0x00 };
                let _ = handle.write_control(req_type, 0x22, val, interface_num as u16, &[], Duration::from_millis(100));
            } else {
                let req_type = request_type(Direction::Out, RequestType::Vendor, Recipient::Device);
                let val = if state { 0x0101 } else { 0x0100 };
                let _ = handle.write_control(req_type, 0x07, val, interface_num as u16, &[], Duration::from_millis(100));
            }
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Some(port) = SERIAL_PORT.lock().unwrap().as_mut() {
            port.write_data_terminal_ready(state).map_err(|e| anyhow!("Failed to set DTR: {}", e))?;
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(not(any(target_os = "android", target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = state;
        Ok(())
    }
}

#[frb(sync)]
pub fn set_rts(state: bool) -> Result<()> {
    #[cfg(target_os = "android")]
    {
        if let Some(handle) = USB_HANDLE.lock().unwrap().as_ref() {
            if let Ok(desc) = handle.device().device_descriptor() {
                if desc.vendor_id() == 0x03EB && desc.product_id() == 0xBA94 {
                    return Ok(());
                }
            }
            let interface_num = *INTERFACE_ID.lock().unwrap();
            let desc = handle.device().device_descriptor().unwrap();
            let is_cdc_acm = desc.vendor_id() == 1240 || desc.vendor_id() == 0x2E8A;

            if is_cdc_acm {
                let req_type = request_type(Direction::Out, RequestType::Class, Recipient::Interface);
                let val = if state { 0x03 } else { 0x00 };
                let _ = handle.write_control(req_type, 0x22, val, interface_num as u16, &[], Duration::from_millis(100));
            } else {
                let req_type = request_type(Direction::Out, RequestType::Vendor, Recipient::Device);
                let val = if state { 0x0202 } else { 0x0200 };
                let _ = handle.write_control(req_type, 0x07, val, interface_num as u16, &[], Duration::from_millis(100));
            }
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Some(port) = SERIAL_PORT.lock().unwrap().as_mut() {
            port.write_request_to_send(state).map_err(|e| anyhow!("Failed to set RTS: {}", e))?;
            Ok(())
        } else {
            Err(anyhow!("USB Not Connected"))
        }
    }

    #[cfg(not(any(target_os = "android", target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = state;
        Ok(())
    }
}

#[frb(sync)]
pub fn write_data(data: Vec<u8>) {
    #[cfg(target_os = "android")]
    {
        let handle_opt = USB_HANDLE.lock().unwrap().clone();
        let ep_out = *EP_OUT.lock().unwrap();
        if let Some(handle) = handle_opt {
            let _ = handle.write_bulk(ep_out, &data, std::time::Duration::from_millis(500));
        }
    }
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Some(port) = SERIAL_PORT.lock().unwrap().as_mut() {
            let _ = port.write_all(&data);
        }
    }
    #[cfg(target_family = "wasm")]
    {
        if let Ok(mut buffer) = WEB_TX_BUFFER.lock() {
            buffer.extend(data);
        }
    }
    #[cfg(not(any(target_os = "android", target_os = "windows", target_os = "linux", target_os = "macos", target_family = "wasm")))]
    {}
}

#[frb(sync)]
pub fn pop_web_tx_data() -> Vec<u8> {
    #[cfg(target_family = "wasm")]
    {
        if let Ok(mut buffer) = WEB_TX_BUFFER.lock() {
            let data: Vec<u8> = buffer.iter().copied().collect();
            buffer.clear();
            return data;
        }
    }
    vec![]
}

pub fn read_data(bytes_to_read: u32, timeout_ms: u32) -> Vec<u8> {
    #[cfg(target_os = "android")]
    {
        let mut result = Vec::new();
        let timeout = Duration::from_millis(timeout_ms as u64);
        let start_time = std::time::Instant::now();

        loop {
            if let Ok(mut buffer) = ANDROID_RX_BUFFER.lock() {
                while result.len() < bytes_to_read as usize && !buffer.is_empty() {
                    if let Some(byte) = buffer.pop_front() {
                        result.push(byte);
                    }
                }
            }

            if result.len() >= bytes_to_read as usize || start_time.elapsed() >= timeout {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(2));
        }
        result
    }

    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Some(port) = SERIAL_PORT.lock().unwrap().as_mut() {
            let mut buf = vec![0u8; bytes_to_read as usize];

            port.set_timeout(Duration::from_millis(timeout_ms as u64)).unwrap_or(());

            match port.read(&mut buf) {
                Ok(len) => {
                    buf.truncate(len);
                    buf
                }
                Err(_) => vec![],
            }
        } else {
            vec![]
        }
    }

    #[cfg(target_family = "wasm")]
    {
        let mut result = Vec::new();
        if let Ok(mut buffer) = WEB_RX_BUFFER.lock() {
            while result.len() < bytes_to_read as usize && !buffer.is_empty() {
                if let Some(byte) = buffer.pop_front() {
                    result.push(byte);
                }
            }
        }
        result
    }

    #[cfg(not(any(target_os = "android", target_os = "windows", target_os = "linux", target_os = "macos", target_family = "wasm")))]
    {
        vec![]
    }
}

#[frb(sync)]
pub fn close_usb() {
    #[cfg(all(not(target_family = "wasm"), not(target_os = "ios")))]
    {
        *ANDROID_RUN_THREAD.lock().unwrap() = false;
        if let Ok(mut buffer) = ANDROID_RX_BUFFER.lock() {
            buffer.clear();
        }

        if let Some(handle) = USB_HANDLE.lock().unwrap().take() {
            let interface_num = *INTERFACE_ID.lock().unwrap();

            #[cfg(target_os = "android")]
            {
                let is_labrador = if let Ok(desc) = handle.device().device_descriptor() {
                    desc.vendor_id() == 0x03EB && desc.product_id() == 0xBA94
                } else {
                    false
                };
                if !is_labrador {
                    let req_type = request_type(Direction::Out, RequestType::Vendor, Recipient::Device);
                    let _ = handle.write_control(req_type, 0x00, 0x0000, interface_num as u16, &[], Duration::from_millis(100));
                    let _ = handle.write_control(req_type, 0x12, 0x000F, interface_num as u16, &[], Duration::from_millis(100));
                }
            }

            let _ = handle.release_interface(interface_num);
            let _ = handle.release_interface(2);
            let _ = handle.release_interface(0);
        }
    }

    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        *SERIAL_PORT.lock().unwrap() = None;
    }

    #[cfg(target_family = "wasm")]
    {
        if let Ok(mut buffer) = WEB_RX_BUFFER.lock() { buffer.clear(); }
        if let Ok(mut buffer) = WEB_TX_BUFFER.lock() { buffer.clear(); }
    }
}

#[frb(sync)]
pub fn check_desktop_device_present() -> bool {
    #[cfg(any(target_os = "windows", target_os = "linux", target_os = "macos"))]
    {
        if let Ok(ports) = serialport::available_ports() {
            for p in ports {
                if let serialport::SerialPortType::UsbPort(info) = p.port_type {
                 if (info.vid == 0x10C4 && info.pid == 0xEA60)
                     || (info.vid == 1240 && info.pid == 223)
                     || (info.vid == 0xCAFE)
                 {
                     return true;
                 }
                }
            }
        }
        if let Ok(context) = rusb::Context::new() {
            if let Ok(devices) = context.devices() {
                for device in devices.iter() {
                    if let Ok(desc) = device.device_descriptor() {
                        if desc.vendor_id() == 0x03EB && desc.product_id() == 0xBA94 {
                            return true;
                        }
                    }
                }
            }
        }
        false
    }

    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        false
    }
}

pub fn wifi_connect(host: String, port: u16) -> Result<()> {
    #[cfg(not(target_family = "wasm"))]
    {
        wifi_disconnect();
        if let Ok(mut buffer) = WIFI_WS_RX_BUFFER.lock() {
            buffer.clear();
        }

        let server_addr = format!("{}:{}", host, port);
        let ws_url = format!("{}{}:{}", "ws://", host, port);

        let addr: std::net::SocketAddr = server_addr.parse()
            .map_err(|_| anyhow!("Invalid IP address format"))?;

        let tcp_stream = std::net::TcpStream::connect_timeout(&addr, std::time::Duration::from_millis(3000))
            .map_err(|e| anyhow!("Network unreachable or timed out: {}", e))?;
        tcp_stream.set_nodelay(true).unwrap_or(());
        tcp_stream
            .set_read_timeout(Some(std::time::Duration::from_millis(3000)))
            .unwrap_or(());
        tcp_stream
            .set_write_timeout(Some(std::time::Duration::from_millis(3000)))
            .unwrap_or(());

        let stream = tungstenite::stream::MaybeTlsStream::Plain(tcp_stream);

        let (socket, _) = tungstenite::client::client(ws_url.as_str(), stream)
            .map_err(|e| anyhow!("WebSocket connection failed: {}", e))?;

        *WIFI_WS_STREAM.lock().unwrap() = Some(socket);
        Ok(())
    }

    #[cfg(target_family = "wasm")]
    {
        let _ = (host, port);
        Ok(())
    }
}

pub fn wifi_read(bytes_to_read: u32, timeout_ms: u32) -> Vec<u8> {
    #[cfg(not(target_family = "wasm"))]
    {
        let mut result = Vec::new();
        let timeout = Duration::from_millis(timeout_ms as u64);
        let start_time = std::time::Instant::now();

        loop {
            if let Ok(mut buffer) = WIFI_WS_RX_BUFFER.lock() {
                while result.len() < bytes_to_read as usize && !buffer.is_empty() {
                    if let Some(byte) = buffer.pop_front() {
                        result.push(byte);
                    }
                }
            }

            if result.len() >= bytes_to_read as usize {
                break;
            }

            let elapsed = start_time.elapsed();
            if elapsed >= timeout {
                break;
            }

            if let Ok(mut socket_lock) = WIFI_WS_STREAM.lock() {
                if let Some(socket) = socket_lock.as_mut() {

                    if let MaybeTlsStream::Plain(s) = socket.get_mut() {
                        let remaining = timeout.saturating_sub(elapsed);
                        s.set_read_timeout(Some(remaining)).unwrap_or(());
                    }

                    match socket.read() {
                        Ok(Message::Binary(data)) => {
                            if let Ok(mut buffer) = WIFI_WS_RX_BUFFER.lock() {
                                buffer.extend(data);

                                const MAX_RX_BUFFER: usize = 5_242_880;
                                if buffer.len() > MAX_RX_BUFFER {
                                    buffer.clear();
                                }
                            }
                        },
                        Ok(Message::Ping(_)) | Ok(Message::Pong(_)) => continue,
                        Err(tungstenite::error::Error::Io(e)) if e.kind() == std::io::ErrorKind::WouldBlock => {
                            break;
                        },
                        _ => break,
                    }
                } else {
                    break;
                }
            } else {
                break;
            }
        }
        return result;
    }

    #[cfg(target_family = "wasm")]
    {
        let _read_val = bytes_to_read;
        let _timeout_val = timeout_ms;

        read_web_data(bytes_to_read)
    }
}

#[frb(sync)]
pub fn wifi_write(data: Vec<u8>) -> Result<()> {
    #[cfg(not(target_family = "wasm"))]
    {
        if let Some(socket) = WIFI_WS_STREAM.lock().unwrap().as_mut() {
            socket.send(Message::Binary(data.into()))
                .map_err(|e| anyhow!("WebSocket write failed: {}", e))?;
            Ok(())
        } else {
            Err(anyhow!("WebSocket not connected"))
        }
    }

    #[cfg(target_family = "wasm")]
    {
        let _ = data;
        Err(anyhow!("On WASM, Dart handles the WebSocket writes directly."))
    }
}

#[frb(sync)]
pub fn wifi_disconnect() {
    #[cfg(not(target_family = "wasm"))]
    {
        if let Some(mut socket) = WIFI_WS_STREAM.lock().unwrap().take() {
            let _ = socket.close(None);
        }
        if let Ok(mut buffer) = WIFI_WS_RX_BUFFER.lock() {
            buffer.clear();
        }
    }

    #[cfg(target_family = "wasm")]
    {
        if let Ok(mut buffer) = WEB_RX_BUFFER.lock() {
            buffer.clear();
        }
    }
}

#[frb(sync)]
pub fn push_web_data(data: Vec<u8>) {
    #[cfg(target_family = "wasm")]
    {
        if let Ok(mut buffer) = WEB_RX_BUFFER.lock() {
            buffer.extend(data);
        }
    }
    #[cfg(not(target_family = "wasm"))]
    {
        let _ = data;
    }
}

#[frb(sync)]
pub fn read_web_data(bytes_to_read: u32) -> Vec<u8> {
    #[cfg(target_family = "wasm")]
    {
        let mut result = Vec::new();
        if let Ok(mut buffer) = WEB_RX_BUFFER.lock() {
            while result.len() < bytes_to_read as usize && !buffer.is_empty() {
                if let Some(byte) = buffer.pop_front() {
                    result.push(byte);
                }
            }
        }
        result
    }
    #[cfg(not(target_family = "wasm"))]
    {
        let _ = bytes_to_read;
        vec![]
    }
}


#[frb(sync)]
pub fn send_scpi_rust(command: String) {
    let mut full_cmd = command.into_bytes();
    full_cmd.push(b'\r');
    full_cmd.push(b'\n');
    write_data(full_cmd);
}

pub fn query_scpi_binary_rust(command: String, timeout_ms: u32) -> Vec<u8> {
    send_scpi_rust(command);

    let mut raw_buffer = Vec::new();
    let start_time = std::time::Instant::now();
    let timeout = std::time::Duration::from_millis(timeout_ms as u64);

    while start_time.elapsed() < timeout {
        let chunk = read_data(2048, 10);

        if !chunk.is_empty() {
            raw_buffer.extend_from_slice(&chunk);
            if let Some(hash_idx) = raw_buffer.iter().position(|&x| x == b'#') {
                if hash_idx > 0 {
                    raw_buffer.drain(0..hash_idx);
                }

                if raw_buffer.len() > 2 {
                    if let Some(num_digits) = (raw_buffer[1] as char).to_digit(10).map(|d| d as usize) {
                        let header_len = 2 + num_digits;
                        if raw_buffer.len() >= header_len {
                            if let Ok(len_str) = std::str::from_utf8(&raw_buffer[2..header_len]) {
                                if let Ok(data_len) = len_str.parse::<usize>() {
                                    let total_frame_len = header_len + data_len;

                                    if raw_buffer.len() >= total_frame_len {
                                        return raw_buffer[header_len..total_frame_len].to_vec();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    vec![]
}

#[frb(sync)]
pub fn send_scpi_raw_rust(mut command: Vec<u8>) {
    command.push(b'\r');
    command.push(b'\n');
    write_data(command);
}

pub fn query_scpi_binary_raw_rust(command: Vec<u8>, timeout_ms: u32) -> Vec<u8> {
    send_scpi_raw_rust(command);

    let mut raw_buffer = Vec::new();
    let start_time = std::time::Instant::now();
    let timeout = std::time::Duration::from_millis(timeout_ms as u64);

    while start_time.elapsed() < timeout {
        let chunk = read_data(2048, 10);

        if !chunk.is_empty() {
            raw_buffer.extend_from_slice(&chunk);
            if let Some(hash_idx) = raw_buffer.iter().position(|&x| x == b'#') {
                if hash_idx > 0 {
                    raw_buffer.drain(0..hash_idx);
                }

                if raw_buffer.len() > 2 {
                    if let Some(num_digits) = (raw_buffer[1] as char).to_digit(10).map(|d| d as usize) {
                        let header_len = 2 + num_digits;
                        if raw_buffer.len() >= header_len {
                            if let Ok(len_str) = std::str::from_utf8(&raw_buffer[2..header_len]) {
                                if let Ok(data_len) = len_str.parse::<usize>() {
                                    let total_frame_len = header_len + data_len;

                                    if raw_buffer.len() >= total_frame_len {
                                        return raw_buffer[header_len..total_frame_len].to_vec();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    vec![]
}