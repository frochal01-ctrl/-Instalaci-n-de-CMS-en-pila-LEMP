# -*- mode: ruby -*-
# vi: set ft=ruby :

# Carga manual del fichero .env sin requerir gemas externas
env_vars = {}
if File.exist?(".env")
  File.readlines(".env").each do |line|
    line = line.strip
    next if line.empty? || line.start_with?("#")
    key, val = line.split("=", 2)
    env_vars[key.strip] = val.strip.gsub(/\A['"]|['"]\z/, "") if key && val
  end
end

vm_name = env_vars["VM_NAME"] || "lempFranciscoRocha"

Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"
  config.vm.hostname = vm_name

  # Mapeo de puertos: 8080 -> 80 (HTTP) y 8443 -> 443 (HTTPS)
  config.vm.network "forwarded_port", guest: 80, host: 8080
  config.vm.network "forwarded_port", guest: 443, host: 8443

  config.vm.provider "virtualbox" do |vb|
    vb.name = vm_name
    vb.memory = "2048"
    vb.cpus = 2
  end

  # Ejecución secuencial de los scripts de aprovisionamiento pasando el entorno .env
  config.vm.provision "shell", path: "provision/lemp.sh", env: env_vars
  config.vm.provision "shell", path: "provision/wordpress.sh", env: env_vars
  config.vm.provision "shell", path: "provision/https.sh", env: env_vars
  config.vm.provision "shell", path: "provision/security.sh", env: env_vars
end

