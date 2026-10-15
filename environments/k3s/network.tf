resource "azurerm_virtual_network" "k3s" {
  name                = "vnet-k3s"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.shared.name
  address_space       = ["10.43.0.0/16"]
  tags                = var.tags
}

# Public address of k3s01. nsg-k3s denies all inbound traffic except UDP 48726.
resource "azurerm_public_ip" "k3s" {
  name                = "pip-k3s"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.shared.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = [var.availability_zone]
  # Applies to inbound flows only; the outbound idle timeout is fixed at 4 minutes.
  idle_timeout_in_minutes = 10
  tags                    = merge(var.tags, { Purpose = "outbound-and-udp-48726" })
}

resource "azurerm_subnet" "k3s" {
  name                            = "snet-k3s"
  resource_group_name             = data.azurerm_resource_group.shared.name
  virtual_network_name            = azurerm_virtual_network.k3s.name
  address_prefixes                = ["10.43.1.0/24"]
  default_outbound_access_enabled = false
  service_endpoints               = ["Microsoft.KeyVault", "Microsoft.Storage"]
}

resource "azurerm_network_security_group" "k3s" {
  name                = "nsg-k3s"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.shared.name
  tags                = var.tags

  security_rule {
    name                       = "AllowUdp48726Inbound"
    priority                   = 1000
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_port_range          = "*"
    destination_port_range     = "48726"
    source_address_prefix      = "*"
    destination_address_prefix = "10.43.1.4"
  }

  # Overrides Azure's default AllowVnetInBound and AllowAzureLoadBalancerInBound rules.
  security_rule {
    name                       = "DenyAllInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "k3s" {
  subnet_id                 = azurerm_subnet.k3s.id
  network_security_group_id = azurerm_network_security_group.k3s.id
}

resource "azurerm_network_interface" "k3s" {
  #checkov:skip=CKV_AZURE_119:nsg-k3s denies all inbound traffic to the public IP except UDP 48726, and the host firewall accepts SSH only from private ranges.
  name                           = "nic-k3s"
  location                       = var.location
  resource_group_name            = data.azurerm_resource_group.shared.name
  accelerated_networking_enabled = true
  tags                           = var.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.k3s.id
    private_ip_address_allocation = "Static"
    private_ip_address            = "10.43.1.4"
    public_ip_address_id          = azurerm_public_ip.k3s.id
  }

  depends_on = [azurerm_subnet_network_security_group_association.k3s]
}
