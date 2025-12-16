#!/bin/bash

# Performance Testing Script for NFS vs Local Disk
# Usage: ./performance_test.sh <local_dir> <nfs_mount_dir>

set -e

# Check arguments
if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <local_dir> <nfs_mount_dir>"
    echo "Example: $0 /tmp/test /mnt/vol0/test"
    exit 1
fi

LOCAL_DIR="$1"
NFS_DIR="$2"
RESULTS_FILE="performance_results_$(date +%Y%m%d_%H%M%S).json"

# Create test directories
mkdir -p "$LOCAL_DIR"
mkdir -p "$NFS_DIR"

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}Starting Performance Tests${NC}"
echo "Local Directory: $LOCAL_DIR"
echo "NFS Directory: $NFS_DIR"
echo "Results will be saved to: $RESULTS_FILE"
echo "---"

# Initialize results JSON
cat > "$RESULTS_FILE" << EOF
{
  "test_date": "$(date -Iseconds)",
  "local_dir": "$LOCAL_DIR",
  "nfs_dir": "$NFS_DIR",
  "tests": []
}
EOF

# add test result to JSON
add_result() {
    local test_name="$1"
    local location="$2"
    local duration="$3"
    local throughput="$4"
    local file_count="$5"
    local total_size="$6"
    
    # Use jq to append result if available, otherwise use simple append
    if command -v jq &> /dev/null; then
        local temp_file=$(mktemp)
        jq --arg name "$test_name" \
           --arg loc "$location" \
           --arg dur "$duration" \
           --arg tp "$throughput" \
           --arg fc "$file_count" \
           --arg ts "$total_size" \
           '.tests += [{
               "test": $name,
               "location": $loc,
               "duration_seconds": $dur,
               "throughput": $tp,
               "file_count": $fc,
               "total_size": $ts
           }]' "$RESULTS_FILE" > "$temp_file"
        mv "$temp_file" "$RESULTS_FILE"
    fi
}

# Test 1: Small files (simulating git clone scenario)
test_small_files() {
    local test_dir="$1"
    local location_name="$2"
    local num_files=1000
    local file_size=4096  # 4KB files
    
    echo -e "\n${YELLOW}Test 1: Small Files (${num_files} files, 4KB each) - ${location_name}${NC}"
    
    local work_dir="${test_dir}/small_files_test"
    rm -rf "$work_dir"
    mkdir -p "$work_dir"
    
    # Write test
    echo "  Writing small files..."
    local start=$(date +%s.%N)
    for i in $(seq 1 $num_files); do
        dd if=/dev/urandom of="${work_dir}/file_${i}.dat" bs=$file_size count=1 2>/dev/null
    done
    sync
    local end=$(date +%s.%N)
    local write_duration=$(echo "$end - $start" | bc)
    local total_mb=$(echo "$num_files * $file_size / 1024 / 1024" | bc)
    local write_throughput=$(echo "scale=2; $total_mb / $write_duration" | bc)
    
    echo "  Write: ${write_duration}s (${write_throughput} MB/s)"
    add_result "small_files_write" "$location_name" "$write_duration" "${write_throughput} MB/s" "$num_files" "${total_mb} MB"
    
    # Read test
    echo "  Reading small files..."
    start=$(date +%s.%N)
    for i in $(seq 1 $num_files); do
        cat "${work_dir}/file_${i}.dat" > /dev/null
    done
    end=$(date +%s.%N)
    local read_duration=$(echo "$end - $start" | bc)
    local read_throughput=$(echo "scale=2; $total_mb / $read_duration" | bc)
    
    echo "  Read: ${read_duration}s (${read_throughput} MB/s)"
    add_result "small_files_read" "$location_name" "$read_duration" "${read_throughput} MB/s" "$num_files" "${total_mb} MB"
    
    # Cleanup
    rm -rf "$work_dir"
}

# Test 2: Large single file
test_large_file() {
    local test_dir="$1"
    local location_name="$2"
    local file_size_mb=1024  # 1GB file
    
    echo -e "\n${YELLOW}Test 2: Large Single File (${file_size_mb}MB) - ${location_name}${NC}"
    
    local work_dir="${test_dir}/large_file_test"
    rm -rf "$work_dir"
    mkdir -p "$work_dir"
    
    # write test
    echo "  Writing large file..."
    local start=$(date +%s.%N)
    dd if=/dev/zero of="${work_dir}/large_file.dat" bs=1M count=$file_size_mb 2>/dev/null
    sync
    local end=$(date +%s.%N)
    local write_duration=$(echo "$end - $start" | bc)
    local write_throughput=$(echo "scale=2; $file_size_mb / $write_duration" | bc)
    
    echo "  Write: ${write_duration}s (${write_throughput} MB/s)"
    add_result "large_file_write" "$location_name" "$write_duration" "${write_throughput} MB/s" "1" "${file_size_mb} MB"
    
    # read test
    echo "  Reading large file..."
    start=$(date +%s.%N)
    cat "${work_dir}/large_file.dat" > /dev/null
    end=$(date +%s.%N)
    local read_duration=$(echo "$end - $start" | bc)
    local read_throughput=$(echo "scale=2; $file_size_mb / $read_duration" | bc)
    
    echo "  Read: ${read_duration}s (${read_throughput} MB/s)"
    add_result "large_file_read" "$location_name" "$read_duration" "${read_throughput} MB/s" "1" "${file_size_mb} MB"
    
    # cleanup
    rm -rf "$work_dir"
}

# Test 3: Gzip/Gunzip operations
test_compression() {
    local test_dir="$1"
    local location_name="$2"
    local file_size_mb=1024  # 1GB file
    
    echo -e "\n${YELLOW}Test 3: Compression/Decompression (${file_size_mb}MB file) - ${location_name}${NC}"
    
    local work_dir="${test_dir}/compression_test"
    rm -rf "$work_dir"
    mkdir -p "$work_dir"
    
    # Create test file
    echo "  Creating test file..."
    dd if=/dev/urandom of="${work_dir}/test_file.dat" bs=1M count=$file_size_mb 2>/dev/null
    
    # Gzip test
    echo "  Compressing file..."
    local start=$(date +%s.%N)
    gzip -c "${work_dir}/test_file.dat" > "${work_dir}/test_file.dat.gz"
    sync
    local end=$(date +%s.%N)
    local gzip_duration=$(echo "$end - $start" | bc)
    local compressed_size=$(stat -f%z "${work_dir}/test_file.dat.gz" 2>/dev/null || stat -c%s "${work_dir}/test_file.dat.gz")
    local compressed_mb=$(echo "scale=2; $compressed_size / 1024 / 1024" | bc)
    
    echo "  Gzip: ${gzip_duration}s (compressed to ${compressed_mb}MB)"
    add_result "gzip" "$location_name" "$gzip_duration" "N/A" "1" "${file_size_mb} MB -> ${compressed_mb} MB"
    
    # Gunzip test
    echo "  Decompressing file..."
    start=$(date +%s.%N)
    gunzip -c "${work_dir}/test_file.dat.gz" > "${work_dir}/test_file_decompressed.dat"
    sync
    end=$(date +%s.%N)
    local gunzip_duration=$(echo "$end - $start" | bc)
    
    echo "  Gunzip: ${gunzip_duration}s"
    add_result "gunzip" "$location_name" "$gunzip_duration" "N/A" "1" "${compressed_mb} MB -> ${file_size_mb} MB"
    
    # Cleanup
    rm -rf "$work_dir"
}

# Test 4: contiuous logging simulation
test_logging() {
    local test_dir="$1"
    local location_name="$2"
    local duration_seconds=30
    local log_size_mb=100
    
    echo -e "\n${YELLOW}Test 4: Continuous Logging (${duration_seconds}s) - ${location_name}${NC}"
    
    local work_dir="${test_dir}/logging_test"
    rm -rf "$work_dir"
    mkdir -p "$work_dir"
    
    echo "  Simulating continuous logging..."
    local start=$(date +%s.%N)
    local count=0
    local end_time=$(($(date +%s) + duration_seconds))
    
    while [ $(date +%s) -lt $end_time ]; do
        echo "$(date -Iseconds) - Log entry $count - $(head -c 1024 /dev/urandom | base64)" >> "${work_dir}/app.log"
        count=$((count + 1))
    done
    sync
    
    local actual_end=$(date +%s.%N)
    local test_duration=$(echo "$actual_end - $start" | bc)
    local log_size=$(stat -f%z "${work_dir}/app.log" 2>/dev/null || stat -c%s "${work_dir}/app.log")
    local log_mb=$(echo "scale=2; $log_size / 1024 / 1024" | bc)
    local throughput=$(echo "scale=2; $log_mb / $test_duration" | bc)
    
    echo "  Wrote ${count} log entries (${log_mb}MB) in ${test_duration}s (${throughput} MB/s)"
    add_result "continuous_logging" "$location_name" "$test_duration" "${throughput} MB/s" "$count" "${log_mb} MB"
    
    # Cleanup
    rm -rf "$work_dir"
}

# Test 5: Log-then-copy 
test_log_and_copy() {
    echo -e "\n${YELLOW}Test 5: Log to Local then Copy to NFS${NC}"
    
    local local_work="${LOCAL_DIR}/log_copy_test"
    local nfs_work="${NFS_DIR}/log_copy_test"
    rm -rf "$local_work" "$nfs_work"
    mkdir -p "$local_work" "$nfs_work"
    
    local duration_seconds=30
    
    # log locally
    echo "  Logging to local disk..."
    local start=$(date +%s.%N)
    local count=0
    local end_time=$(($(date +%s) + duration_seconds))
    
    while [ $(date +%s) -lt $end_time ]; do
        echo "$(date -Iseconds) - Log entry $count - $(head -c 1024 /dev/urandom | base64)" >> "${local_work}/app.log"
        count=$((count + 1))
    done
    sync
    local log_end=$(date +%s.%N)
    local log_duration=$(echo "$log_end - $start" | bc)
    
    # copy 
    echo "  Copying to NFS..."
    local copy_start=$(date +%s.%N)
    cp "${local_work}/app.log" "${nfs_work}/app.log"
    sync
    local copy_end=$(date +%s.%N)
    local copy_duration=$(echo "$copy_end - $copy_start" | bc)
    
    local log_size=$(stat -f%z "${local_work}/app.log" 2>/dev/null || stat -c%s "${local_work}/app.log")
    local log_mb=$(echo "scale=2; $log_size / 1024 / 1024" | bc)
    local total_duration=$(echo "$log_duration + $copy_duration" | bc)
    
    echo "  Log phase: ${log_duration}s"
    echo "  Copy phase: ${copy_duration}s"
    echo "  Total: ${total_duration}s (${log_mb}MB, ${count} entries)"
    
    add_result "log_then_copy_logging" "local" "$log_duration" "N/A" "$count" "${log_mb} MB"
    add_result "log_then_copy_copy" "local->nfs" "$copy_duration" "N/A" "1" "${log_mb} MB"
    add_result "log_then_copy_total" "combined" "$total_duration" "N/A" "$count" "${log_mb} MB"
    
    # Cleanup
    rm -rf "$local_work" "$nfs_work"
}

# run tests
echo -e "\n${GREEN}=== Running Tests on LOCAL disk ===${NC}"
test_small_files "$LOCAL_DIR" "local"
test_large_file "$LOCAL_DIR" "local"
test_compression "$LOCAL_DIR" "local"
test_logging "$LOCAL_DIR" "local"

echo -e "\n${GREEN}=== Running Tests on NFS mount ===${NC}"
test_small_files "$NFS_DIR" "nfs"
test_large_file "$NFS_DIR" "nfs"
test_compression "$NFS_DIR" "nfs"
test_logging "$NFS_DIR" "nfs"

echo -e "\n${GREEN}=== Running Comparative Test ===${NC}"
test_log_and_copy

echo -e "\n${GREEN}=== Test Complete ===${NC}"
echo "Results saved to: $RESULTS_FILE"
echo ""
echo "To view results:"
echo "  cat $RESULTS_FILE | jq ."
echo ""
echo "To generate HTML report:"
echo "  ./generate_report.py $RESULTS_FILE"
