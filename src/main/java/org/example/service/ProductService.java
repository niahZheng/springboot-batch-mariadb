package org.example.service;

import org.example.model.Product;
import org.example.repository.ProductRepository;
import org.springframework.batch.core.Job;
import org.springframework.batch.core.JobParameters;
import org.springframework.batch.core.JobParametersBuilder;
import org.springframework.batch.core.launch.JobLauncher;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
public class ProductService {

    @Autowired
    private ProductRepository productRepository;

    @Autowired
    private JobLauncher jobLauncher;

    @Autowired
    private Job importProductsJob;

    public List<Product> getAllProducts() {
        return productRepository.findAll();
    }

    public void importProducts() throws Exception {
        JobParameters jobParameters = new JobParametersBuilder()
                .addLong("startAt", System.currentTimeMillis())
                .toJobParameters();
        jobLauncher.run(importProductsJob, jobParameters);
    }
}
