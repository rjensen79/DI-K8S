# Patches px-deploy's terraform/vsphere/main.tf so the workers get their own size (see the Makefile).
# px-deploy uses one vsphere_cpu / vsphere_memory for all VMs. The master keeps the template values.
# Variables: cpu = worker vCPUs, mem = worker memory in GB.
/^[[:space:]]*num_cpus[[:space:]]*=[[:space:]]*var\.vsphere_cpu/ {
  print "  num_cpus         = each.value.role == \"master\" ? var.vsphere_cpu : " cpu
  next
}
/^[[:space:]]*memory[[:space:]]*=[[:space:]]*var\.vsphere_memory/ {
  print "  memory           = (each.value.role == \"master\" ? var.vsphere_memory : " mem ") * 1024"
  next
}
{ print }
