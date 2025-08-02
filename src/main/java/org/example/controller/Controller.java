package org.example.controller;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.example.model.Product;
import org.example.service.ProductService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@Slf4j
@RestController
@RequestMapping("/product")
@RequiredArgsConstructor
public class Controller {

    @Autowired
    private ProductService productService;

//    http://localhost:8080/api/product
    @GetMapping
    public List<Product> getAllProducts() {
        return productService.getAllProducts();
    }

//    http://localhost:8080/api/product/import
    @PostMapping("/import")
    public String importProducts() {
        try {
            productService.importProducts();
            return "Batch job started successfully";
        } catch (Exception e) {
            e.printStackTrace();
            return "Error starting batch job: " + e.getMessage();
        }
    }
}
