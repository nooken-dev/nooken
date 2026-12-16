/* Exercise the private Dozen ICD on each adapter. Use a readback buffer
 * to verify the full destination, including guards outside each write. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <vulkan/vulkan.h>
#define VK(call)                                                                                       \
    do {                                                                                               \
        VkResult r = (call);                                                                           \
        if (r != VK_SUCCESS) {                                                                         \
            fprintf(stderr, "failed %s %d at %d\n", #call, r, __LINE__);                               \
            exit(2);                                                                                   \
        }                                                                                              \
    } while (0)
#define SLAB (2u * 1024 * 1024)
#define LENGTH (8u * SLAB + 512u)
#define PATTERN 0x7ab10a4du
static VkDevice device;
static VkPhysicalDeviceMemoryProperties memory;
static VkCommandBuffer cmd;
static VkQueue queue;
static VkBuffer target, readback;
static VkDeviceMemory targetmem, readmem;

static void buffer(VkBuffer *out, VkDeviceMemory *allocation, VkBufferUsageFlags usage,
                   VkMemoryPropertyFlags needed)
{
    VkBufferCreateInfo bi = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = LENGTH, .usage = usage};
    VK(vkCreateBuffer(device, &bi, NULL, out));
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(device, *out, &req);
    unsigned index = 0;
    for (; index < memory.memoryTypeCount; index++)
        if ((req.memoryTypeBits & (1u << index)) &&
            ((memory.memoryTypes[index].propertyFlags & needed) == needed))
            break;
    if (index == memory.memoryTypeCount)
        exit(3);
    VkMemoryAllocateInfo ci = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                               .allocationSize = req.size,
                               .memoryTypeIndex = index};
    VK(vkAllocateMemory(device, &ci, NULL, allocation));
    VK(vkBindBufferMemory(device, *out, *allocation, 0));
}

static void barrier(VkAccessFlags src, VkAccessFlags dst, VkPipelineStageFlags after)
{
    VkMemoryBarrier b = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = src, .dstAccessMask = dst};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, after, 0, 1, &b, 0, NULL, 0, NULL);
}

static const uint32_t *submit_and_read(void)
{
    barrier(VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT);
    VkBufferCopy region = {0, 0, LENGTH};
    vkCmdCopyBuffer(cmd, target, readback, 1, &region);
    barrier(VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_HOST_READ_BIT, VK_PIPELINE_STAGE_HOST_BIT);
    VK(vkEndCommandBuffer(cmd));
    VkSubmitInfo submit = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cmd};
    VK(vkQueueSubmit(queue, 1, &submit, VK_NULL_HANDLE));
    VK(vkQueueWaitIdle(queue));
    uint32_t *got;
    VK(vkMapMemory(device, readmem, 0, LENGTH, 0, (void **)&got));
    return got;
}

static void run(VkDeviceSize off, VkDeviceSize len, uint32_t value)
{
    VkCommandBufferBeginInfo start = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    VK(vkBeginCommandBuffer(cmd, &start));
    vkCmdFillBuffer(cmd, target, 0, VK_WHOLE_SIZE, PATTERN);
    barrier(VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT);
    vkCmdFillBuffer(cmd, target, off, len, value);
    const uint32_t *got = submit_and_read();
    if (len == VK_WHOLE_SIZE)
        len = LENGTH - off;
    for (unsigned i = 0; i < LENGTH / 4; i++) {
        uint32_t expect = (4u * i >= off && 4u * i < off + len) ? value : PATTERN;
        if (got[i] != expect) {
            fprintf(stderr, "mismatch offset=%lu size=%lu word=%u got=%x expected=%x\n", off, len, i,
                    got[i], expect);
            exit(4);
        }
    }
    vkUnmapMemory(device, readmem);
    printf("PASS offset=%lu size=%lu value=%x guard+data verified\n", off, len, value);
}

static void cycle(VkCommandPool pool)
{
    enum { WORDS = 16384, PASSES = 18 };
    uint32_t data[WORDS];
    for (unsigned pass = 0; pass < PASSES; pass++) {
        switch (pass % 6) {
        case 0:
            VK(vkResetCommandPool(device, pool, 0));
            break;
        case 1:
            VK(vkResetCommandBuffer(cmd, 0));
            break;
        case 2:
            VK(vkResetCommandBuffer(cmd, VK_COMMAND_BUFFER_RESET_RELEASE_RESOURCES_BIT));
            break;
        case 3:
            VK(vkResetCommandPool(device, pool, VK_COMMAND_POOL_RESET_RELEASE_RESOURCES_BIT));
            break;
        default:
            break;
        }
        VkCommandBufferBeginInfo start = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        VK(vkBeginCommandBuffer(cmd, &start));
        vkCmdFillBuffer(cmd, target, 0, VK_WHOLE_SIZE, 0);
        barrier(VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_WRITE_BIT,
                VK_PIPELINE_STAGE_TRANSFER_BIT);
        unsigned count = (pass % 4 == 0) ? 70 : 8 + pass;
        for (unsigned n = 0; n < count; n++) {
            for (unsigned j = 0; j < WORDS; j++)
                data[j] = ((pass + 1) << 24) ^ (n << 16) ^ j;
            vkCmdUpdateBuffer(cmd, target, n * sizeof data, sizeof data, data);
        }
        const uint32_t *map = submit_and_read();
        for (unsigned i = 0; i < LENGTH / 4; i++) {
            uint32_t expected =
                (i < WORDS * count) ? ((pass + 1) << 24) ^ ((i / WORDS) << 16) ^ (i % WORDS) : 0;
            if (map[i] != expected) {
                fprintf(stderr, "pass=%u word=%u got=%x expected=%x\n", pass, i, map[i], expected);
                exit(6);
            }
        }
        vkUnmapMemory(device, readmem);
    }
    printf("PASS 18 command buffer cycles including >4 MiB, normal, explicit release and implicit "
           "resets\n");
}

static void check_adapter(VkPhysicalDevice adapter)
{
    VkPhysicalDeviceProperties props;
    vkGetPhysicalDeviceProperties(adapter, &props);
    printf("device=%s\n", props.deviceName);
    vkGetPhysicalDeviceMemoryProperties(adapter, &memory);
    float priority = 1;
    VkDeviceQueueCreateInfo q = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                                 .queueFamilyIndex = 0,
                                 .queueCount = 1,
                                 .pQueuePriorities = &priority};
    VkDeviceCreateInfo deviceInfo = {.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                                     .queueCreateInfoCount = 1,
                                     .pQueueCreateInfos = &q};
    VK(vkCreateDevice(adapter, &deviceInfo, NULL, &device));
    vkGetDeviceQueue(device, 0, 0, &queue);
    buffer(&target, &targetmem, VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
           VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    buffer(&readback, &readmem, VK_BUFFER_USAGE_TRANSFER_DST_BIT,
           VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    VkCommandPoolCreateInfo pi = {.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
                                  .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT};
    VkCommandPool pool;
    VK(vkCreateCommandPool(device, &pi, NULL, &pool));
    VkCommandBufferAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
                                      .commandPool = pool,
                                      .commandBufferCount = 1};
    VK(vkAllocateCommandBuffers(device, &ai, &cmd));
    run(4, 4, 0);
    run(12, 4096, 0);
    run(16, SLAB - 4, 0);
    run(32, SLAB, 0);
    run(36, SLAB + 4, 0);
    run(12, 15840000, 0);
    run(4, 1440000, 0);
    run(4, VK_WHOLE_SIZE, 0);
    run(0, VK_WHOLE_SIZE, 0);
    run(4, SLAB + 4, 0xbf85f8cd);
    cycle(pool);
    vkDestroyCommandPool(device, pool, NULL);
    vkDestroyBuffer(device, target, NULL);
    vkDestroyBuffer(device, readback, NULL);
    vkFreeMemory(device, targetmem, NULL);
    vkFreeMemory(device, readmem, NULL);
    vkDestroyDevice(device, NULL);
}

int main(void)
{
    VkInstance instance;
    VkInstanceCreateInfo ii = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
    VK(vkCreateInstance(&ii, NULL, &instance));
    VkPhysicalDevice phys[8];
    uint32_t count = 8;
    VK(vkEnumeratePhysicalDevices(instance, &count, phys));
    if (!count)
        return 5;
    for (uint32_t i = 0; i < count; ++i)
        check_adapter(phys[i]);
    vkDestroyInstance(instance, NULL);
}
