use anyhow::{anyhow, Result};
use byteorder::{LittleEndian, ReadBytesExt, WriteBytesExt};
use std::io::Cursor;

use crate::frb_generated::StreamSink;
use crate::api::common::{read_data, set_baud_rate, write_data};

const FLASH_UNLOCK_KEY: u32 = 0x00AA0055;

#[derive(Clone, Debug)]
pub enum FlashState {
    Connecting,
    Erasing,
    Writing { progress_percent: i32 },
    Verifying,
    Finished,
    Error { message: String },
}

#[derive(Clone)]
struct Segment {
    address: u32,
    data: Vec<u8>,
}

fn read_exact(size: u32, timeout_ms: u32) -> Result<Vec<u8>> {
    let mut buf = Vec::new();

    #[cfg(target_family = "wasm")]
    let mut loops = 0;

    #[cfg(not(target_family = "wasm"))]
    let start_time = std::time::Instant::now();
    #[cfg(not(target_family = "wasm"))]
    let timeout = std::time::Duration::from_millis(timeout_ms as u64);

    while buf.len() < size as usize {
        #[cfg(target_family = "wasm")]
        {
            loops += 1;
            if loops > (timeout_ms * 10_000) {
                return Err(anyhow!("Read timeout: Expected {} bytes, got {}", size, buf.len()));
            }
        }

        #[cfg(not(target_family = "wasm"))]
        {
            if start_time.elapsed() > timeout {
                return Err(anyhow!("Read timeout: Expected {} bytes, got {}", size, buf.len()));
            }
        }

        let chunk = read_data(size - buf.len() as u32, 100);
        if !chunk.is_empty() {
            buf.extend(chunk);
            #[cfg(target_family = "wasm")]
            { loops = 0; }
        } else {
            #[cfg(not(target_family = "wasm"))]
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
    }
    Ok(buf)
}

fn exchange(
    command: u8,
    data_len: u16,
    unlock: u32,
    addr: u32,
    payload: &[u8],
    timeout_ms: u32,
) -> Result<Vec<u8>> {
    let mut tx = Vec::new();
    tx.write_u8(command)?;
    tx.write_u16::<LittleEndian>(data_len)?;
    tx.write_u32::<LittleEndian>(unlock)?;
    tx.write_u32::<LittleEndian>(addr)?;
    tx.extend_from_slice(payload);

    write_data(tx);

    let header = read_exact(11, timeout_ms)?;
    if header[0] != command {
        return Err(anyhow!("Command echo mismatch: expected 0x{:02X}, got 0x{:02X}", command, header[0]));
    }

    if command == 0x00 {
        let remainder = read_exact(26, timeout_ms)?;
        let mut resp = header;
        resp.extend(remainder);
        return Ok(resp);
    }

    let success = read_exact(1, timeout_ms)?;
    if success[0] != 0x01 {
        return Err(anyhow!("Bootloader error code: 0x{:02X}", success[0]));
    }

    let remainder_len = match command {
        0x0B => 8,
        0x08 => 2,
        _ => 0,
    };

    let mut resp = header;
    resp.extend(success);
    if remainder_len > 0 {
        let remainder = read_exact(remainder_len, timeout_ms)?;
        resp.extend(remainder);
    }

    Ok(resp)
}

fn get_local_checksum(data: &[u8]) -> u16 {
    let mut chksum: u32 = 0;
    for chunk in data.chunks(4) {
        if chunk.len() >= 3 {
            chksum += chunk[0] as u32 + ((chunk[1] as u32) << 8) + chunk[2] as u32;
        }
    }
    (chksum & 0xFFFF) as u16
}

const MAX_PROGRAM_RANGE_PC: u32 = 0x0020_0000;
const MAX_FLASH_BUFFER_BYTES: u32 = MAX_PROGRAM_RANGE_PC * 2;

/// Validates that the program address range is non-empty and within safe allocation bounds.
fn validate_program_range(program_start: u32, program_end: u32) -> Result<u32> {
    if program_end <= program_start {
        return Err(anyhow!(
            "Invalid program address range: start 0x{:08X}, end 0x{:08X}",
            program_start,
            program_end
        ));
    }
    let range = program_end - program_start;
    if range > MAX_PROGRAM_RANGE_PC {
        return Err(anyhow!(
            "Program address range too large: 0x{:08X} PC units (max 0x{:08X})",
            range,
            MAX_PROGRAM_RANGE_PC
        ));
    }
    Ok(range)
}

/// Validates chunking geometry and returns the aligned maximum payload size in bytes.
fn validate_chunk_geometry(
    program_start: u32,
    program_end: u32,
    max_packet: u16,
    write_size: u16,
) -> Result<u32> {
    validate_program_range(program_start, program_end)?;
    if write_size == 0 {
        return Err(anyhow!("Invalid bootloader write size: must be greater than 0"));
    }
    if write_size % 2 != 0 {
        return Err(anyhow!(
            "Invalid bootloader write size ({}): must be an even nonzero byte count",
            write_size
        ));
    }
    if max_packet <= 11 {
        return Err(anyhow!(
            "Invalid bootloader max packet length ({}): must be greater than 11",
            max_packet
        ));
    }

    let max_payload_bytes =
        ((max_packet as u32 - 11) / (write_size as u32)) * (write_size as u32);
    if max_payload_bytes == 0 {
        return Err(anyhow!(
            "Invalid bootloader packet geometry: max packet length ({}) cannot fit a write block ({})",
            max_packet,
            write_size
        ));
    }

    Ok(max_payload_bytes)
}

/// Validates erase geometry and returns the number of pages to erase.
fn validate_erase_pages(program_start: u32, program_end: u32, erase_size: u16) -> Result<u16> {
    let range = validate_program_range(program_start, program_end)?;
    if erase_size == 0 {
        return Err(anyhow!("Invalid bootloader erase size: must be greater than 0"));
    }
    if range % (erase_size as u32) != 0 {
        return Err(anyhow!(
            "Invalid bootloader erase geometry: program range (0x{:X}) is not a multiple of erase size ({})",
            range,
            erase_size
        ));
    }

    let pages = range / (erase_size as u32);
    u16::try_from(pages).map_err(|_| anyhow!("Erase page count exceeds u16::MAX: {}", pages))
}

fn prepare_flash_chunks(hex_str: &str, program_start: u32, program_end: u32, max_packet: u16, write_size: u16) -> Result<Vec<Segment>> {
    let max_payload_bytes =
        validate_chunk_geometry(program_start, program_end, max_packet, write_size)?;

    let num_pc_addresses = program_end - program_start;
    let mut mem_size_bytes = num_pc_addresses
        .checked_mul(2)
        .ok_or_else(|| anyhow!("Program memory size overflow"))?;

    let rem = mem_size_bytes % (write_size as u32);
    if rem != 0 {
        mem_size_bytes = mem_size_bytes
            .checked_add((write_size as u32) - rem)
            .ok_or_else(|| anyhow!("Aligned memory size overflow"))?;
    }

    if mem_size_bytes > MAX_FLASH_BUFFER_BYTES {
        return Err(anyhow!(
            "Aligned flash buffer size too large: {} bytes (max {})",
            mem_size_bytes,
            MAX_FLASH_BUFFER_BYTES
        ));
    }

    let mut flash_mem = vec![0xFFu8; mem_size_bytes as usize];
    let mut has_data = vec![false; mem_size_bytes as usize];

    let mut ext_lin_addr: u32 = 0;
    let mut ext_seg_addr: u32 = 0;

    for record in ihex::Reader::new(hex_str) {
        let rec = match record {
            Ok(r) => r,
            Err(e) => return Err(anyhow!("HEX parse error: {:?}", e)),
        };

        match rec {
            ihex::Record::ExtendedLinearAddress(addr) => {
                ext_lin_addr = (addr as u32) << 16;
                ext_seg_addr = 0;
            }
            ihex::Record::ExtendedSegmentAddress(addr) => {
                ext_seg_addr = (addr as u32) << 4;
                ext_lin_addr = 0;
            }
            ihex::Record::Data { offset, value } => {
                let base_hex_addr = ext_lin_addr
                    .checked_add(ext_seg_addr)
                    .and_then(|v| v.checked_add(offset as u32))
                    .ok_or_else(|| anyhow!("HEX record base address overflow"))?;

                for (i, &byte) in value.iter().enumerate() {
                    let hex_addr = base_hex_addr
                        .checked_add(i as u32)
                        .ok_or_else(|| anyhow!("HEX record byte address overflow"))?;
                    let pc_addr = hex_addr / 2;

                    if pc_addr >= program_start && pc_addr < program_end {
                        let pc_offset = pc_addr - program_start;
                        let byte_offset = (pc_offset * 2) + (hex_addr % 2);

                        flash_mem[byte_offset as usize] = byte;
                        has_data[byte_offset as usize] = true;
                    }
                }
            }
            ihex::Record::EndOfFile => break,
            _ => {}
        }
    }

    let mut segments: Vec<Segment> = Vec::new();
    let mut i = 0;

    while i < mem_size_bytes {
        let block_end = std::cmp::min(i + (write_size as u32), mem_size_bytes);
        let mut block_has_data = false;

        for j in i..block_end {
            if has_data[j as usize] {
                block_has_data = true;
                break;
            }
        }

        if block_has_data {
            let block_data = &flash_mem[i as usize .. block_end as usize];
            let block_pc_addr = program_start + (i / 2);

            if let Some(last) = segments.last_mut() {
                let last_end_pc = last.address + (last.data.len() as u32 / 2);
                if last_end_pc == block_pc_addr {
                    last.data.extend_from_slice(block_data);
                } else {
                    segments.push(Segment { address: block_pc_addr, data: block_data.to_vec() });
                }
            } else {
                segments.push(Segment { address: block_pc_addr, data: block_data.to_vec() });
            }
        }
        i += write_size as u32;
    }

    let mut chunks = Vec::new();

    for seg in segments {
        let mut offset = 0;
        while offset < seg.data.len() {
            let take = std::cmp::min(max_payload_bytes as usize, seg.data.len() - offset);
            chunks.push(Segment {
                address: seg.address + (offset as u32 / 2),
                data: seg.data[offset .. offset + take].to_vec(),
            });
            offset += take;
        }
    }

    Ok(chunks)
}

pub fn flash_firmware(hex_str: String, progress_sink: StreamSink<FlashState>) -> Result<()> {
    let _ = progress_sink.add(FlashState::Connecting);

    match flash_inner(hex_str, &progress_sink) {
        Ok(_) => { Ok(()) }
        Err(e) => {
            let err_msg = format!("Flasher failed: {}", e);
            let _ = progress_sink.add(FlashState::Error { message: err_msg });
            Ok(())
        }
    }
}

fn flash_inner(hex_str: String, progress_sink: &StreamSink<FlashState>) -> Result<()> {
    let baud_rates = [115200, 460800, 1000000];
    let mut version_resp = Vec::new();

    for baud in baud_rates {
        set_baud_rate(baud).unwrap_or(());
        let _ = read_data(2048, 100);

        for _ in 0..4 {
            if let Ok(resp) = exchange(0x00, 0, 0, 0, &[], 500) {
                version_resp = resp;
                break;
            }
        }
        if !version_resp.is_empty() {
            break;
        }
    }

    if version_resp.is_empty() {
        return Err(anyhow!("Board did not respond at any baud rate. Are you sure the status LED was blinking in bootloader mode?"));
    }

    let mut cursor = Cursor::new(&version_resp[11..]);
    let _version = cursor.read_u16::<LittleEndian>()?;
    let max_packet_length = cursor.read_u16::<LittleEndian>()?;
    let _1 = cursor.read_u16::<LittleEndian>()?;
    let _device_id = cursor.read_u16::<LittleEndian>()?;
    let _2 = cursor.read_u16::<LittleEndian>()?;
    let erase_size = cursor.read_u16::<LittleEndian>()?;
    let write_size = cursor.read_u16::<LittleEndian>()?;

    let mem_resp = exchange(0x0B, 0, 0, 0, &[], 2000)?;
    let mut cursor = Cursor::new(&mem_resp[12..]);
    let program_start = cursor.read_u32::<LittleEndian>()?;
    let raw_program_end = cursor.read_u32::<LittleEndian>()?;
    let program_end = raw_program_end.checked_add(2).ok_or_else(|| {
        anyhow!("Invalid program end address overflow: 0x{:08X}", raw_program_end)
    })?;
    let pages_to_erase = validate_erase_pages(program_start, program_end, erase_size)?;

    let chunks = prepare_flash_chunks(&hex_str, program_start, program_end, max_packet_length, write_size)?;
    let total_bytes: usize = chunks.iter().map(|c| c.data.len()).sum();

    if total_bytes == 0 {
        return Err(anyhow!("Hex file is empty or missing physical flash data."));
    }

    let _ = progress_sink.add(FlashState::Erasing);

    if let Err(e) = exchange(0x03, pages_to_erase, FLASH_UNLOCK_KEY, program_start, &[], 15000) {
        return Err(anyhow!("Bulk erase failed: {}", e));
    }

    let mut written_bytes = 0;
    for chunk in chunks {
        exchange(0x02, chunk.data.len() as u16, FLASH_UNLOCK_KEY, chunk.address, &chunk.data, 2000)?;
        let chk_resp = exchange(0x08, chunk.data.len() as u16, 0, chunk.address, &[], 2000)?;
        let remote_checksum = Cursor::new(&chk_resp[12..]).read_u16::<LittleEndian>()?;
        let local_checksum = get_local_checksum(&chunk.data);

        if remote_checksum != local_checksum {
            return Err(anyhow!("Checksum mismatch at 0x{:08X}", chunk.address));
        }

        written_bytes += chunk.data.len();
        let percent = (written_bytes as f32 / total_bytes as f32 * 100.0) as i32;
        let _ = progress_sink.add(FlashState::Writing { progress_percent: percent });
    }

    let _ = progress_sink.add(FlashState::Verifying);

    if let Err(e) = exchange(0x0A, 0, 0, 0, &[], 5000) {
        return Err(anyhow!("Self Verify Failed: Bootloader rejected flash integrity. Error: {}", e));
    }

    let _ = exchange(0x09, 0, 0, 0, &[], 1000);

    let _ = progress_sink.add(FlashState::Finished);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE_HEX: &str = ":0400000001020304F2\n:00000001FF\n";
    const MULTI_CHUNK_HEX: &str = ":080000000102030405060708D4\n:00000001FF\n";
    const OVERFLOW_HEX: &str =
        ":0400000001020304F2\n:02000004FFFFFC\n:02FFFF000102FD\n:00000001FF\n";

    #[test]
    fn prepare_flash_chunks_rejects_invalid_write_size() {
        let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, 0x0100, 64, 0)
            .err()
            .expect("zero write_size must error");
        assert!(err.to_string().contains("write size"));

        let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, 0x0100, 64, 3)
            .err()
            .expect("odd write_size must error");
        assert!(err.to_string().contains("even"));
    }

    #[test]
    fn prepare_flash_chunks_rejects_small_max_packet() {
        for max_packet in [0u16, 10, 11] {
            let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, 0x0100, max_packet, 4)
                .err()
                .expect("max_packet <= 11 must error");
            assert!(err.to_string().contains("max packet length"));
        }

        let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, 0x0100, 12, 4)
            .err()
            .expect("max_packet - 11 < write_size must error instead of looping");
        assert!(err.to_string().contains("cannot fit a write block"));
    }

    #[test]
    fn prepare_flash_chunks_rejects_invalid_program_range() {
        assert!(prepare_flash_chunks(SAMPLE_HEX, 0x0100, 0x0100, 64, 4).is_err());
        assert!(prepare_flash_chunks(SAMPLE_HEX, 0x0200, 0x0100, 64, 4).is_err());

        let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, MAX_PROGRAM_RANGE_PC + 1, 64, 4)
            .err()
            .expect("oversized range must error");
        assert!(err.to_string().contains("too large"));

        let err = prepare_flash_chunks(SAMPLE_HEX, 0x0000, MAX_PROGRAM_RANGE_PC, 64, 6)
            .err()
            .expect("aligned buffer exceeding MAX_FLASH_BUFFER_BYTES must error");
        assert!(err.to_string().contains("too large"));
    }

    #[test]
    fn prepare_flash_chunks_rejects_hex_address_overflow() {
        let err = prepare_flash_chunks(OVERFLOW_HEX, 0x0000, 0x0100, 64, 4)
            .err()
            .expect("overflowing HEX address must error");
        assert!(err.to_string().contains("overflow"));
    }

    #[test]
    fn validate_erase_pages_checks_bounds() {
        assert!(validate_erase_pages(0x0000, 0x0100, 0).is_err());
        assert!(validate_erase_pages(0x0200, 0x0100, 16).is_err());
        assert!(validate_erase_pages(0x0000, 0x0101, 16).is_err());
        assert!(validate_erase_pages(0x0000, MAX_PROGRAM_RANGE_PC + 1, 16).is_err());
        assert_eq!(validate_erase_pages(0x0000, 0x0100, 16).unwrap(), 16);
    }

    #[test]
    fn prepare_flash_chunks_splits_valid_hex_into_aligned_chunks() {
        let chunks = prepare_flash_chunks(MULTI_CHUNK_HEX, 0x0000, 0x0010, 15, 4).unwrap();
        assert_eq!(chunks.len(), 2);
        assert_eq!(chunks[0].address, 0x0000);
        assert_eq!(chunks[0].data, vec![0x01, 0x02, 0x03, 0x04]);
        assert_eq!(chunks[1].address, 0x0002);
        assert_eq!(chunks[1].data, vec![0x05, 0x06, 0x07, 0x08]);
    }
}